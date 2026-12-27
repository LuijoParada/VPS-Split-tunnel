# Generates vpn.ico next to this script (run before build.bat to embed the icon).
Add-Type -AssemblyName System.Drawing

$icoPath = Join-Path $PSScriptRoot "vpn.ico"
$bmp = New-Object System.Drawing.Bitmap(64, 64)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
$g.Clear([System.Drawing.Color]::Transparent)

$bgBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(24, 24, 27))
$borderPen = New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(34, 197, 94), 4)
$g.FillEllipse($bgBrush, 3, 3, 58, 58)
$g.DrawEllipse($borderPen, 3, 3, 58, 58)

$shieldBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(34, 197, 94))
$pts = [System.Drawing.Point[]]@(
    (New-Object System.Drawing.Point(32, 14)),
    (New-Object System.Drawing.Point(47, 20)),
    (New-Object System.Drawing.Point(47, 33)),
    (New-Object System.Drawing.Point(32, 49)),
    (New-Object System.Drawing.Point(17, 33)),
    (New-Object System.Drawing.Point(17, 20))
)
$g.FillPolygon($shieldBrush, $pts)

$innerBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(24, 24, 27))
$g.FillEllipse($innerBrush, 27, 26, 10, 10)

$ms = New-Object System.IO.MemoryStream
$bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
$pngBytes = $ms.ToArray()
$ms.Dispose(); $g.Dispose(); $bmp.Dispose()

$icoStream = [System.IO.File]::Open($icoPath, [System.IO.FileMode]::Create)
$bw = New-Object System.IO.BinaryWriter($icoStream)
$bw.Write([UInt16]0)
$bw.Write([UInt16]1)
$bw.Write([UInt16]1)
$bw.Write([Byte]64)
$bw.Write([Byte]64)
$bw.Write([Byte]0)
$bw.Write([Byte]0)
$bw.Write([UInt16]1)
$bw.Write([UInt16]32)
$bw.Write([UInt32]$pngBytes.Length)
$bw.Write([UInt32]22)
$bw.Write($pngBytes)
$bw.Close(); $icoStream.Close()

Write-Host "Generated $icoPath" -ForegroundColor Green
