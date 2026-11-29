# Builds windows/src/Pengu.Pet/Assets/Pengu.ico from the Mac app icon PNGs (D13: same icon on Windows).
# Entries 16, 24, 32, 48, 64, 128, 256 px, each stored as PNG (supported by Windows Vista and later).
# Run from anywhere:  powershell -File windows/tools/make-icon.ps1
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$repo = (Resolve-Path "$PSScriptRoot\..\..").Path
$src = Join-Path $repo 'Resources\Assets.xcassets\AppIcon.appiconset'
$out = Join-Path $repo 'windows\src\Pengu.Pet\Assets\Pengu.ico'

# Each size from the closest source image at or above it (exact sizes are used as is).
$sources = @{ 16 = 'icon_16x16@1x.png'; 32 = 'icon_32x32@1x.png'; 64 = 'icon_32x32@2x.png'; 128 = 'icon_128x128@1x.png'; 256 = 'icon_256x256@1x.png' }
function Get-PngBytes([int]$size) {
    $exact = $sources[$size]
    if ($exact) { return ,[IO.File]::ReadAllBytes((Join-Path $src $exact)) }   # ',' keeps the byte[] whole
    $from = ($sources.Keys | Where-Object { $_ -ge $size } | Sort-Object | Select-Object -First 1)
    $img = [Drawing.Image]::FromFile((Join-Path $src $sources[$from]))
    try {
        $bmp = New-Object Drawing.Bitmap $size, $size, ([Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $g = [Drawing.Graphics]::FromImage($bmp)
        $g.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $g.CompositingQuality = [Drawing.Drawing2D.CompositingQuality]::HighQuality
        $g.DrawImage($img, 0, 0, $size, $size)
        $g.Dispose()
        $ms = New-Object IO.MemoryStream
        $bmp.Save($ms, [Drawing.Imaging.ImageFormat]::Png)
        $bmp.Dispose()
        return ,$ms.ToArray()
    } finally { $img.Dispose() }
}

$sizes = 16, 24, 32, 48, 64, 128, 256
$images = New-Object 'System.Collections.Generic.List[byte[]]'
foreach ($s in $sizes) { $images.Add((Get-PngBytes $s)) }
$ms = New-Object IO.MemoryStream
$w = New-Object IO.BinaryWriter $ms
$w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$sizes.Count)   # ICONDIR: reserved, type 1 = icon, count
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
    $s = $sizes[$i]; $b = $images[$i]
    $w.Write([byte]($s % 256)); $w.Write([byte]($s % 256))                 # width, height (0 = 256)
    $w.Write([byte]0); $w.Write([byte]0)                                     # palette count, reserved
    $w.Write([uint16]1); $w.Write([uint16]32)                                # planes, bits per pixel
    $w.Write([uint32]$b.Length); $w.Write([uint32]$offset)
    $offset += $b.Length
}
foreach ($b in $images) { $w.Write($b) }
$w.Flush()
New-Item -ItemType Directory -Force (Split-Path $out) | Out-Null
[IO.File]::WriteAllBytes($out, $ms.ToArray())
"wrote $out ($($ms.Length) bytes, sizes $($sizes -join ', '))"
