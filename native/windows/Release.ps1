# Windows distribution: detached CMS over the exact UTF-8 bytes of catalog.json.
param(
    [ValidateSet('catalog','install')] [string] $Action,
    [uri] $Url,
    [string] $Stage,
    [string] $Version,
    [string] $Digest
)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Security
Add-Type -AssemblyName System.IO.Compression.FileSystem
Add-Type -AssemblyName System.Net.Http
$pin=$env:AZORA_WINDOWS_SIGNER_SHA256
$catalog=[uri]$env:AZORA_STUDIO_CATALOG_URL
if ($pin -notmatch '^[0-9a-fA-F]{64}$' -or $catalog.Scheme -ne 'https' -or $catalog.AbsolutePath -notlike '*/catalog.json') {
    throw 'Set the HTTPS catalog URL and pinned Windows release certificate SHA-256.'
}
$handler=New-Object Net.Http.HttpClientHandler
$handler.AllowAutoRedirect=$false
$http=New-Object Net.Http.HttpClient($handler)
$http.Timeout=[TimeSpan]::FromMinutes(10)
function Read-Release([uri]$Address,[long]$Limit,[IO.Stream]$OutputStream) {
    $reply=$http.GetAsync($Address,[Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
    try {
        $null=$reply.EnsureSuccessStatusCode()
        $stream=$reply.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
        $buf=New-Object byte[] 65536
        while (($count=$stream.Read($buf,0,$buf.Length)) -gt 0) {
            $Limit-=$count
            if ($Limit -lt 0) {throw 'Release exceeds size limit'}
            $OutputStream.Write($buf,0,$count)
        }
    } finally { $reply.Dispose() }
}
$body=New-Object IO.MemoryStream
$sig=New-Object IO.MemoryStream
Read-Release $catalog 65536 $body
Read-Release ([uri]($catalog.AbsoluteUri+'.p7s')) 65536 $sig
$content=[Security.Cryptography.Pkcs.ContentInfo]::new($body.ToArray())
$cms=[Security.Cryptography.Pkcs.SignedCms]::new($content,$true)
$cms.Decode($sig.ToArray())
if ($cms.SignerInfos.Count -ne 1) {throw 'Expected one release signer'}
$cms.CheckSignature($false)
$sha=[Security.Cryptography.SHA256]::Create()
$fingerprint=[BitConverter]::ToString($sha.ComputeHash($cms.SignerInfos[0].Certificate.RawData)).Replace('-','')
if ($fingerprint -ne $pin) {throw 'Unexpected Windows release signer'}
$json=[Text.Encoding]::UTF8.GetString($body.ToArray())
if ($Action -eq 'catalog') {
    [Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
    [Console]::Write($json)
    exit 0
}
$record=@(($json|ConvertFrom-Json).studio | Where-Object {
    $_.version -ceq $Version -and $_.sha256 -ceq $Digest -and $_.file -cmatch '^[A-Za-z0-9][A-Za-z0-9.+-]*\.zip$' -and
    [uri]::new($catalog,$_.file).AbsoluteUri -ceq $Url.AbsoluteUri
})
if ($record.Count -ne 1 -or $Digest -cnotmatch '^[a-f0-9]{64}$') {throw 'Release is absent from signed catalog'}
$archive=Join-Path $Stage 'studio.zip'
$file=[IO.File]::Open($archive,[IO.FileMode]::CreateNew)
try { Read-Release $Url 1073741824 $file } finally { $file.Dispose() }
if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $Digest) {throw 'Wrong package hash'}
$zip=[IO.Compression.ZipFile]::OpenRead($archive)
try {
    [long]$total=0
    foreach ($entry in $zip.Entries) {
        $total+=$entry.Length
        if ($entry.FullName -match '(^/|\\|:|(^|/)\.\.?(/|$))' -or $total -gt 4294967296) {throw 'Invalid release entry'}
    }
} finally { $zip.Dispose() }
[IO.Compression.ZipFile]::ExtractToDirectory($archive,(Join-Path $Stage 'package'))
