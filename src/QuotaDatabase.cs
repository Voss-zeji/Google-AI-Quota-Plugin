using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.Runtime.InteropServices;

[assembly: DefaultDllImportSearchPaths(DllImportSearchPath.System32)]

// Windows ships SQLite. Use its UTF-16 API so paths and user-entered text round-trip.
public sealed class QuotaDatabase : IDisposable
{
    private const string Library = "winsqlite3.dll";
    private IntPtr db;

    [DllImport(Library, CallingConvention = CallingConvention.Cdecl, CharSet = CharSet.Unicode, ExactSpelling = true)]
    private static extern int sqlite3_open16(string path, out IntPtr db);
    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern int sqlite3_close(IntPtr db);
    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern int sqlite3_busy_timeout(IntPtr db, int ms);
    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern IntPtr sqlite3_errmsg16(IntPtr db);
    [DllImport(Library, CallingConvention = CallingConvention.Cdecl, CharSet = CharSet.Unicode, ExactSpelling = true)]
    private static extern int sqlite3_prepare16_v2(IntPtr db, string sql, int bytes, out IntPtr statement, IntPtr tail);
    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern int sqlite3_bind_parameter_count(IntPtr statement);
    [DllImport(Library, CallingConvention = CallingConvention.Cdecl, CharSet = CharSet.Unicode, ExactSpelling = true)]
    private static extern int sqlite3_bind_text16(IntPtr statement, int index, string value, int bytes, IntPtr destructor);
    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern int sqlite3_step(IntPtr statement);
    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern int sqlite3_column_count(IntPtr statement);
    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern IntPtr sqlite3_column_name16(IntPtr statement, int index);
    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern IntPtr sqlite3_column_text16(IntPtr statement, int index);
    [DllImport(Library, CallingConvention = CallingConvention.Cdecl)]
    private static extern int sqlite3_finalize(IntPtr statement);

    public QuotaDatabase(string path)
    {
        try {
            Check(sqlite3_open16(path, out db));
            Check(sqlite3_busy_timeout(db, 5000));
        } catch {
            Dispose();
            throw;
        }
    }

    private void Check(int code)
    {
        if (code != 0)
            throw new InvalidOperationException("SQLite " + code + " " + Marshal.PtrToStringUni(sqlite3_errmsg16(db)));
    }

    public List<Hashtable> Run(string sql, params object[] values)
    {
        if (db == IntPtr.Zero) throw new ObjectDisposedException("QuotaDatabase");
        IntPtr statement;
        Check(sqlite3_prepare16_v2(db, sql, -1, out statement, IntPtr.Zero));
        try {
            if (sqlite3_bind_parameter_count(statement) != values.Length)
                throw new ArgumentException("Incorrect parameter count");
            for (int i = 0; i < values.Length; ++i) {
                if (values[i] == null) continue; // Unbound parameters are SQL NULL.
                string text = Convert.ToString(values[i], CultureInfo.InvariantCulture);
                Check(sqlite3_bind_text16(statement, i + 1, text, text.Length * 2, new IntPtr(-1)));
            }
            var rows = new List<Hashtable>();
            int status;
            while ((status = sqlite3_step(statement)) == 100) { // SQLITE_ROW
                var row = new Hashtable(StringComparer.OrdinalIgnoreCase);
                for (int i = 0; i < sqlite3_column_count(statement); ++i) {
                    string key = Marshal.PtrToStringUni(sqlite3_column_name16(statement, i));
                    row[key] = Marshal.PtrToStringUni(sqlite3_column_text16(statement, i));
                }
                rows.Add(row);
            }
            if (status != 101) Check(status); // SQLITE_DONE
            return rows;
        } finally { sqlite3_finalize(statement); }
    }

    public void Dispose()
    {
        if (db != IntPtr.Zero) {
            sqlite3_close(db);
            db = IntPtr.Zero;
        }
    }
}
