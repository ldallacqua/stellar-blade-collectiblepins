# Calls the Nexus Mods API (v1 or v3) with the key the Sovngarde project keeps in Windows Credential Manager.
# The key is read in this process only, never printed, and only sent to api.nexusmods.com. A "key" field in a response is removed.
# Steps for a release upload: docs/RELEASING.md.
# Usage: tools\nexus-api.ps1 -Method GET -Url https://api.nexusmods.com/v1/users/validate.json [-Body '<json>'] [-Raw]
param(
    [string]$Method = "GET",
    [Parameter(Mandatory = $true)][string]$Url,
    [string]$Body,
    [string]$BodyFile,
    [switch]$Raw
)
$ErrorActionPreference = "Stop"
if ($Url -notmatch '^https://api\.nexusmods\.com/') { throw "Only api.nexusmods.com is allowed." }
Add-Type -Namespace Cred -Name Native -MemberDefinition @'
[DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
public static extern bool CredReadW(string target, int type, int flags, out IntPtr credential);
[DllImport("advapi32.dll")]
public static extern void CredFree(IntPtr buffer);
'@
function Read-NexusKey {
    foreach ($t in @("Sovngarde_NexusApiKey", "ModOrganizer2_APIKEY")) {
        $p = [IntPtr]::Zero
        if ([Cred.Native]::CredReadW($t, 1, 0, [ref]$p)) {
            try {
                # CREDENTIALW: Flags(4) Type(4) TargetName(ptr) Comment(ptr) LastWritten(8) BlobSize(4) [pad] Blob(ptr)
                $ps = [IntPtr]::Size
                $sizeOff = 8 + 2 * $ps + 8
                $size = [Runtime.InteropServices.Marshal]::ReadInt32($p, $sizeOff)
                $blobOff = $sizeOff + 4
                if ($ps -eq 8) { $blobOff = $sizeOff + 8 }
                $blob = [Runtime.InteropServices.Marshal]::ReadIntPtr($p, $blobOff)
                if ($size -gt 0 -and $blob -ne [IntPtr]::Zero) {
                    return [Runtime.InteropServices.Marshal]::PtrToStringUni($blob, [int]($size / 2))
                }
            } finally { [Cred.Native]::CredFree($p) }
        }
    }
    throw "No Nexus API key found in Credential Manager."
}
$key = Read-NexusKey
$headers = @{ apikey = $key; "Application-Name" = "CollectiblePins-release"; "Application-Version" = "1.0.0" }
$args2 = @{ Method = $Method; Uri = $Url; Headers = $headers; UseBasicParsing = $true }
if ($BodyFile) { $Body = Get-Content -Raw -Encoding UTF8 $BodyFile }
if ($Body) { $args2.Body = [Text.Encoding]::UTF8.GetBytes($Body); $args2.ContentType = "application/json" }
try {
    $r = Invoke-WebRequest @args2
    $status = [int]$r.StatusCode
    $text = $r.Content
    if ($text -is [byte[]]) { $text = [Text.Encoding]::UTF8.GetString($text) }
} catch {
    $resp = $_.Exception.Response
    if (-not $resp) { throw }
    $status = [int]$resp.StatusCode
    $sr = New-Object IO.StreamReader($resp.GetResponseStream())
    $text = $sr.ReadToEnd()
}
$text = $text -replace [regex]::Escape($key), "<KEY>"
$text = $text -replace '"key"\s*:\s*"[^"]*"', '"key":"<removed>"'
"HTTP $status"
$text
