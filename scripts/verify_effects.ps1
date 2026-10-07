param(
    [string]$Adb = 'C:\dev\android-sdk\platform-tools\adb.exe',
    [string]$Ffmpeg = "$PSScriptRoot/../.tooling/ffmpeg/ffmpeg-9.0.2-essentials_build/bin/ffmpeg.exe"
)
$ErrorActionPreference = 'Stop'
$artifactRoot = [IO.Path]::GetFullPath("$PSScriptRoot/../test-artifacts/effects")
New-Item -ItemType Directory -Force $artifactRoot | Out-Null

# Pull only synthetic outputs from the isolated effects test database.
foreach ($variant in @('forward','boom','mono','camera-audio','warm','cool','vivid','4k')) {
    $startInfo = New-Object Diagnostics.ProcessStartInfo
    $startInfo.FileName = $Adb
    $startInfo.Arguments = "exec-out run-as id.booth360.videobooth cat files/effects-test/captures/$variant/result.mp4"
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardOutput = $true
    $process = [Diagnostics.Process]::Start($startInfo)
    $stream = [IO.File]::Create("$artifactRoot/$variant.mp4")
    try { $process.StandardOutput.BaseStream.CopyTo($stream) } finally { $stream.Dispose() }
    $process.WaitForExit()
    if ($process.ExitCode -ne 0) { throw "Unable to retrieve $variant" }
    $process.Dispose()
}

Add-Type -TypeDefinition @'
using System;
public static class EffectPixels {
    public static double Difference(byte[] a, byte[] b) {
        if(a.Length != b.Length || a.Length == 0) throw new Exception("Invalid frame");
        double total=0;
        for(int i=0;i<a.Length;i++) total+=Math.Abs((int)a[i]-b[i]);
        return total/a.Length;
    }
    public static double MonoError(byte[] a) {
        double total=0; int count=0;
        for(int y=15;y<145;y++) for(int x=5;x<85;x++) {
            int p=(y*90+x)*3;
            total+=Math.Abs((int)a[p]-a[p+1])+Math.Abs((int)a[p+1]-a[p+2]); count+=2;
        }
        return total/count;
    }
    public static double Rms(byte[] a) {
        double total=0;
        for(int i=0;i+1<a.Length;i+=2) { double s=BitConverter.ToInt16(a,i)/32768.0; total+=s*s; }
        return Math.Sqrt(total/(a.Length/2));
    }
}
'@
function Get-Frame([string]$Name, [double]$Seconds) {
    $time = $Seconds.ToString('F6',[Globalization.CultureInfo]::InvariantCulture)
    $path = "$artifactRoot/frame.rgb"
    & $Ffmpeg -hide_banner -loglevel error -y -ss $time -i "$artifactRoot/$Name.mp4" -frames:v 1 -vf scale=90:160 -pix_fmt rgb24 -f rawvideo $path
    if ($LASTEXITCODE -ne 0) { throw "Decode failed: $Name" }
    return ,([IO.File]::ReadAllBytes($path))
}
$correct = @(); $wrong = @()
foreach ($time in @(.2,.6,1.2,2.3)) {
    $reference = Get-Frame forward $time
    $errors = foreach ($offset in @(-.033333,0,.033333)) {
        $sample = Get-Frame boom (5 - $time - 1.0/30 + $offset)
        [EffectPixels]::Difference($reference,$sample)
    }
    $best = ($errors | Measure-Object -Minimum).Minimum
    $correct += $best
    $wrong += [EffectPixels]::Difference($reference,(Get-Frame boom (2.5 + $time)))
    if ($best -gt 8) { throw "Reverse frame mismatch at $time seconds: $best" }
}
$correctMean = ($correct | Measure-Object -Average).Average
$wrongMean = ($wrong | Measure-Object -Average).Average
if ($wrongMean -lt $correctMean + .5) { throw 'Fixture does not prove reverse direction' }

foreach ($time in @(.8,4.2)) {
    $mono = Get-Frame mono $time
    if ([EffectPixels]::MonoError($mono) -gt 3) { throw 'Monochrome filter failed' }
    $top = (2 * 90 + 45) * 3
    $bottom = (157 * 90 + 45) * 3
    if ($mono[$top] -lt 180 -or $mono[$top+2] -gt 90) { throw 'Top PNG color/orientation changed' }
    if ($mono[$bottom+2] -lt 180 -or $mono[$bottom] -gt 90) { throw 'Bottom PNG color/orientation changed' }
}
$audio = @{}
foreach ($variant in @('boom','camera-audio')) {
    $pcm = "$artifactRoot/$variant.pcm"
    & $Ffmpeg -hide_banner -loglevel error -y -ss 4 -i "$artifactRoot/$variant.mp4" -t 0.5 -vn -ac 1 -ar 16000 -f s16le $pcm
    if ($LASTEXITCODE -ne 0) { throw 'Audio decode failed' }
    $bytes = [IO.File]::ReadAllBytes($pcm)
    $audio[$variant] = if ($bytes.Length -gt 0) { [EffectPixels]::Rms($bytes) } else { 0 }
}
if ($audio['boom'] -lt .01) { throw 'Music missing from reverse half' }
if ($audio['camera-audio'] -gt .001) { throw 'Camera audio should be silent during reverse' }
$report = @{reverseMeanError=$correctMean; sameOrderMeanError=$wrongMean; audioRms=$audio; result='PASS'} | ConvertTo-Json -Depth 4
$report | Set-Content "$artifactRoot/verification.json"
$report
