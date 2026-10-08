param(
    [Parameter(Mandatory=$true)][string]$Forward,
    [Parameter(Mandatory=$true)][string]$Boomerang,
    [string]$Ffmpeg = ''
)
$ErrorActionPreference = 'Stop'
if (!$Ffmpeg) { $Ffmpeg = "$PSScriptRoot/../.tooling/ffmpeg/ffmpeg-9.0.2-essentials_build/bin/ffmpeg.exe" }
$verificationRoot = [IO.Path]::GetFullPath("$PSScriptRoot/../test-artifacts/reverse-frames")
New-Item -ItemType Directory -Force $verificationRoot | Out-Null
& $Ffmpeg -hide_banner -loglevel error -y -i $Forward -an -vf 'fps=30,scale=90:160' -pix_fmt rgb24 -f rawvideo "$verificationRoot/forward.rgb"
if ($LASTEXITCODE -ne 0) { throw 'Forward decode failed' }
& $Ffmpeg -hide_banner -loglevel error -y -i $Boomerang -an -vf 'fps=30,scale=90:160' -pix_fmt rgb24 -f rawvideo "$verificationRoot/boom.rgb"
if ($LASTEXITCODE -ne 0) { throw 'Boomerang decode failed' }
Add-Type -TypeDefinition @'
using System;
public static class ReverseFrames {
    const int Stride=90*160*3;
    static double Diff(byte[] a,int ai,byte[] b,int bi) {
        double sum=0;
        for(int i=0;i<Stride;i++) sum+=Math.Abs((int)a[ai*Stride+i]-b[bi*Stride+i]);
        return sum/Stride;
    }
    public static double[] Compare(byte[] forward,byte[] boom) {
        int n=forward.Length/Stride, count=boom.Length/Stride;
        if(Math.Abs(count-2*n)>2) throw new Exception("Decoded frame duration mismatch");
        double[] errors=new double[n]; double sum=0;
        int sameRun=0,maxSame=0;
        for(int i=0;i<n;i++) {
            int target=count-1-i; double best=255;
            for(int delta=-2;delta<=2;delta++) {
                int candidate=target+delta;
                if(candidate>=n && candidate<count) best=Math.Min(best,Diff(forward,i,boom,candidate));
            }
            errors[i]=best; sum+=best;
            int j=n+i;
            if(j>n && j<count && Diff(boom,j,boom,j-1)<0.01) sameRun++; else sameRun=0;
            maxSame=Math.Max(maxSame,sameRun);
        }
        Array.Sort(errors);
        return new double[]{sum/n,errors[(int)((n-1)*.95)],errors[n-1],maxSame/30.0,n};
    }
}
'@
$stats=[ReverseFrames]::Compare([IO.File]::ReadAllBytes("$verificationRoot/forward.rgb"),[IO.File]::ReadAllBytes("$verificationRoot/boom.rgb"))
$report=@{meanError=$stats[0];p95Error=$stats[1];maxError=$stats[2];reverseIdenticalRunSeconds=$stats[3];comparedFrames=$stats[4]}
$report | ConvertTo-Json
if ($stats[1] -gt 8) { throw 'Reverse sequence does not match forward frames' }
