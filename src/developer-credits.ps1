# The Developer Program benefits view is separate from Cloud Billing usage reports.
# Parse only visible USD credit cards. Never retain clipboard text or billing account names.
function ConvertFrom-DeveloperBenefits([string]$Text) {
    if (!$Text -or $Text.Length -gt 200000) { throw 'CreditFormat' }
    $text = ($Text -replace '[\u00a0\u202f\t]+',' ' -replace '[\u200b-\u200f\ufeff]','' -replace '[\u2018\u2019]',"'") -replace '\r',''
    $cn = @('一','二','三','四','五','六','七','八','九','十','十一','十二')
    $months = [cultureinfo]::InvariantCulture.DateTimeFormat
    $monthLine = "(?im)^ *(?:(?<name>[a-z]{3,9}|[一二三四五六七八九十]{1,3}月) *'? *(?<year>20\d\d|\d\d)|(?<year>20\d\d)年 *(?<number>1[0-2]|0?[1-9])月) *$"
    $cards = [regex]::Matches($text,$monthLine)
    $result = @{}
    for ($i=0; $i -lt $cards.Count; $i++) {
        $card = $cards[$i]
        $start = $card.Index + $card.Length
        $end = if ($i + 1 -lt $cards.Count) { $cards[$i+1].Index } else { $text.Length }
        $lines = @($text.Substring($start,$end-$start).Trim().Split([char]10) | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        $title = $lines[0]
        if (!$title -or $title -notmatch 'Cloud' -or $title -notmatch 'Gen(?:erative)?\s*AI|生成式\s*AI' -or $title -notmatch 'credit|赠金') { continue }
        if ($title -notmatch '(?<![A-Za-z])(?:US|USD\s*)?\$\s*(\d+(?:\.\d{1,2})?)(?![\d.,])') { throw 'CreditFormat' }
        $issued = [decimal]$Matches[1]
        $name = $card.Groups['name'].Value
        $year = [int]$card.Groups['year'].Value
        if ($year -lt 100) { $year += 2000 }
        $month = [int]$card.Groups['number'].Value
        if ($name -like '*月') { $month = 1 + [array]::IndexOf($cn,$name.TrimEnd('月')) }
        elseif ($name) {
            $month = 1 + [array]::IndexOf($months.AbbreviatedMonthNames,[cultureinfo]::InvariantCulture.TextInfo.ToTitleCase($name.Substring(0,3).ToLowerInvariant()))
        }
        if ($month -lt 1 -or $month -gt 12 -or $issued -le 0) { throw 'CreditFormat' }
        $key = '{0:D4}-{1:D2}' -f $year,$month
        $body = ($lines | Select-Object -First 14) -join ' '
        if ($body -notmatch '(?:到期时间|有效期至|到期日期|Expires?(?:\s+on)?|Expiration date)\s*[:：]?\s*(?<date>20\d\d年\s*\d{1,2}月\s*\d{1,2}日|20\d\d-\d\d-\d\d|[a-z]{3,9}\s+\d{1,2},?\s+20\d\d|\d{1,2}\s+[a-z]{3,9}\s+20\d\d)') { throw 'CreditFormat' }
        $rawDate = $Matches.date -replace '[年月]','-' -replace '日','' -replace ',',''
        $until = [datetime]::MinValue
        if (![datetime]::TryParseExact($rawDate,[string[]]@('yyyy-M-d','MMM d yyyy','MMMM d yyyy','d MMM yyyy','d MMMM yyyy'),
            [cultureinfo]::InvariantCulture,[Globalization.DateTimeStyles]::AllowWhiteSpaces,[ref]$until)) { throw 'CreditFormat' }
        $remaining = $null
        $amountLabel = '(?:剩余赠金|剩余抵用金|赠金余额|Remaining (?:credits?|balance|value)|Credits? remaining)\s*[:：]?\s*'
        if ($body -match ($amountLabel+'(?:US|USD\s*)?\$\s*(\d+(?:\.\d{1,2})?)(?![\d.,])')) {
            $remaining = [decimal]$Matches[1]
            if ($remaining -gt $issued) { throw 'CreditFormat' }
            $status = 'applied'
        } elseif ($body -match $amountLabel) { throw 'CreditFormat' }
        elseif ($body -match '选择结算账号|(?:select|choose) (?:a |your )?billing account|未领取|unclaimed') { $status='pending' }
        elseif ($body -match '已应用|已领取|\b(?:Applied|Claimed|Redeemed)\b') { $status='applied' }
        elseif ($body -match '已过期|\bExpired\b') { $status='expired' }
        else { throw 'CreditFormat' }
        if ($result.ContainsKey($key)) { throw 'CreditDuplicate' }
        $result[$key] = [pscustomobject]@{
            Month=$key; Amount=$issued; Remaining=$remaining; Status=$status; Expires=$until.ToString('yyyy-MM-dd')
        }
    }
    if (!$result.Count) { throw 'CreditFormat' }
    $result.Values | Sort-Object Month -Descending
}

function Save-DeveloperCredits([string]$Account, [object[]]$Cards, [datetimeoffset]$Timestamp = [datetimeoffset]::Now) {
    if (!$Account -or $Account -ne (Read-QuotaProfile).accountHash -or !$Cards.Count) { throw 'CreditAccount' }
    $checked = [TimeZoneInfo]::ConvertTime($Timestamp,$beijing).ToString('yyyy-MM-dd HH:mm:ss zzz')
    $db = Open-QuotaDatabase
    try {
        [void]$db.Run('BEGIN IMMEDIATE')
        $query = @'
INSERT INTO developer_credits(account_key,grant_month,issued_cents,remaining_cents,status,expires_on,checked_cst)
VALUES(?,?,?,?,?,?,?)
ON CONFLICT(account_key,grant_month) DO UPDATE SET
 issued_cents=excluded.issued_cents, remaining_cents=excluded.remaining_cents, status=excluded.status,
 expires_on=excluded.expires_on, checked_cst=excluded.checked_cst
WHERE excluded.checked_cst >= developer_credits.checked_cst
'@
        foreach ($c in $Cards) {
            $left = if ($null -ne $c.Remaining) { [long]($c.Remaining * 100) }
            [void]$db.Run($query,$Account,$c.Month,[long]($c.Amount * 100),$left,$c.Status,$c.Expires,$checked)
        }
        [void]$db.Run('COMMIT')
    } finally { $db.Dispose() }
}

function Read-DeveloperCredits {
    $key = (Read-QuotaProfile).accountHash
    if (!$key -or !(Test-Path -LiteralPath $historyPath)) { return }
    $db = Open-QuotaDatabase
    try {
        $query = 'SELECT * FROM developer_credits WHERE account_key=? ORDER BY grant_month DESC'
        foreach ($row in $db.Run($query,$key)) {
            [pscustomobject]@{
                Month=$row.grant_month; Amount=[decimal]$row.issued_cents / 100
                Remaining=$(if ($null -ne $row.remaining_cents) { [decimal]$row.remaining_cents / 100 })
                Status=$row.status; Expires=$row.expires_on; CheckedCST=$row.checked_cst
            }
        }
    } finally { $db.Dispose() }
}
