# Zeichnet App-Icon und Android-TV-Banner. Danach: dart run flutter_launcher_icons
Add-Type -AssemblyName System.Drawing
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$out = Join-Path $root 'assets\branding'
$bannerDir = Join-Path $root 'android\app\src\main\res\drawable-xhdpi'
New-Item -ItemType Directory -Force $out, $bannerDir | Out-Null

$dark = [Drawing.Color]::FromArgb(255, 11, 14, 24)
$blue = [Drawing.Color]::FromArgb(255, 63, 124, 255)
$cyan = [Drawing.Color]::FromArgb(255, 37, 211, 214)

function New-RoundedPath([single]$x, [single]$y, [single]$w, [single]$h, [single]$r) {
  $p = New-Object Drawing.Drawing2D.GraphicsPath
  $d = 2 * $r
  $p.AddArc($x, $y, $d, $d, 180, 90)
  $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
  $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
  $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
  $p.CloseFigure()
  $p
}

# Bildschirm mit Play-Dreieck, zentriert um (cx, cy); s ist die Breite.
function Add-Mark($g, [single]$cx, [single]$cy, [single]$s) {
  $h = $s * 0.68
  $rect = New-Object Drawing.RectangleF ($cx - $s / 2), ($cy - $h / 2), $s, $h
  $brush = New-Object Drawing.Drawing2D.LinearGradientBrush $rect, $blue, $cyan, 30
  $g.FillPath($brush, (New-RoundedPath $rect.X $rect.Y $s $h ($s * 0.13)))
  $t = $s * 0.17
  $points = [Drawing.PointF[]]@(
    (New-Object Drawing.PointF ($cx - $t * 0.75), ($cy - $t)),
    (New-Object Drawing.PointF ($cx + $t * 1.05), $cy),
    (New-Object Drawing.PointF ($cx - $t * 0.75), ($cy + $t)))
  $g.FillPolygon([Drawing.Brushes]::White, $points)
}

function New-Canvas([int]$w, [int]$h, $color) {
  $bmp = New-Object Drawing.Bitmap $w, $h
  $g = [Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = 'AntiAlias'
  $g.TextRenderingHint = 'AntiAliasGridFit'
  $g.Clear($color)
  $bmp, $g
}

foreach ($size in 1024, 256) {
  $bmp, $g = New-Canvas $size $size $dark
  Add-Mark $g ($size / 2) ($size / 2) ($size * 0.7)
  $bmp.Save((Join-Path $out "icon_$size.png")); $g.Dispose(); $bmp.Dispose()
}

# Adaptives Android-Icon: Motiv bleibt innerhalb der sicheren Zone.
$bmp, $g = New-Canvas 1024 1024 ([Drawing.Color]::Transparent)
Add-Mark $g 512 512 560
$bmp.Save((Join-Path $out 'icon_foreground.png')); $g.Dispose(); $bmp.Dispose()

# Der TV-Launcher erwartet 320x180 Pixel in xhdpi.
$bmp, $g = New-Canvas 320 180 $dark
Add-Mark $g 72 90 92
$font = New-Object Drawing.Font 'Segoe UI Semibold', 27, ([Drawing.FontStyle]::Regular), ([Drawing.GraphicsUnit]::Pixel)
$g.DrawString("Denn's IPTV", $font, [Drawing.Brushes]::White, 130, 71)
$bmp.Save((Join-Path $bannerDir 'tv_banner.png')); $g.Dispose(); $bmp.Dispose()
