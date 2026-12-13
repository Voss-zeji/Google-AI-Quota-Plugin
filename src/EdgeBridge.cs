using System;
using System.IO;
using System.IO.Pipes;
using System.Security.Principal;
using System.Text;
using System.Threading.Tasks;

internal static class EdgeBridge
{
    private const string Origin = "chrome-extension://aljhmndogpmchdhdfompdganiofaknco/";
    private const int MaxPayload = 64 * 1024;
    private static readonly Encoding Utf8 = new UTF8Encoding(false, true);

    private static void Main(string[] args)
    {
        if (args.Length == 0 || !string.Equals(args[0], Origin, StringComparison.Ordinal))
            return;

        string pipeName;
#if BRIDGE_TEST
        Guid testId;
        if (args.Length < 2 || !Guid.TryParseExact(args[1], "N", out testId))
            return;
        pipeName = "GeminiMembership.Edge.Test." + testId.ToString("N");
#else
        using (WindowsIdentity identity = WindowsIdentity.GetCurrent())
            pipeName = "GeminiMembership.Edge." + identity.User.Value;
#endif
        try
        {
            using (var pipe = new NamedPipeClientStream(".", pipeName, PipeDirection.InOut,
                PipeOptions.Asynchronous, TokenImpersonationLevel.Identification))
            {
                pipe.Connect(2000);
                var browser = Task.Run(() => PumpBrowser(Console.OpenStandardInput(), pipe));
                var desktop = Task.Run(() => PumpDesktop(new BufferedStream(pipe), Console.OpenStandardOutput()));
                // The other pump may be blocked on a read. Its thread is a background thread.
                Task.WaitAny(browser, desktop);
            }
        }
        catch (TimeoutException) { }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }

    private static void PumpBrowser(Stream input, Stream pipe)
    {
        var header = new byte[4];
        var payload = new byte[MaxPayload];
        while (ReadExactly(input, header, header.Length))
        {
            uint length = (uint)header[0] | ((uint)header[1] << 8) |
                ((uint)header[2] << 16) | ((uint)header[3] << 24);
            if (length == 0 || length > MaxPayload ||
                !ReadExactly(input, payload, (int)length))
                return;

            if (Array.IndexOf(payload, (byte)10, 0, (int)length) >= 0 ||
                !IsValidPayload(payload, (int)length))
                return;

            pipe.Write(payload, 0, (int)length);
            pipe.WriteByte(10);
            pipe.Flush();
        }
    }

    private static void PumpDesktop(Stream pipe, Stream output)
    {
        var frame = new byte[4 + MaxPayload];
        int length = 0;
        int next;
        while ((next = pipe.ReadByte()) != -1)
        {
            if (next == 10)
            {
                if (!IsValidPayload(frame, length, 4))
                    return;

                frame[0] = (byte)length;
                frame[1] = (byte)(length >> 8);
                frame[2] = (byte)(length >> 16);
                output.Write(frame, 0, length + 4);
                output.Flush();
                length = 0;
            }
            else
            {
                if (length == MaxPayload || next == 13)
                    return;
                frame[4 + length++] = (byte)next;
            }
        }
    }

    private static bool IsValidPayload(byte[] payload, int length, int offset = 0)
    {
        if (length == 0 || Array.IndexOf(payload, (byte)13, offset, length) >= 0 ||
            (length >= 3 && payload[offset] == 0xef && payload[offset + 1] == 0xbb &&
             payload[offset + 2] == 0xbf))
            return false;

        try
        {
            Utf8.GetCharCount(payload, offset, length);
            return true;
        }
        catch (DecoderFallbackException)
        {
            return false;
        }
    }

    private static bool ReadExactly(Stream stream, byte[] buffer, int length)
    {
        int offset = 0;
        while (offset < length)
        {
            int count = stream.Read(buffer, offset, length - offset);
            if (count == 0)
                return false;
            offset += count;
        }
        return true;
    }
}
