# Zeichnet App-Icon und Android-TV-Banner. Danach: dart run flutter_launcher_icons
Add-Type -AssemblyName System.Drawing
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$out = Join-Path $root 'assets\branding'
$bannerDir = Join-Path $root 'android\app\src\main\res\drawable-xhdpi'
New-Item -ItemType Directory -Force $out, $bannerDir | Out-Null

$dark = [Drawing.Color]::FromArgb(255, 5, 6, 13)
$cyan = [Drawing.Color]::FromArgb(255, 34, 211, 238)
$violet = [Drawing.Color]::FromArgb(255, 139, 92, 246)
$pink = [Drawing.Color]::FromArgb(255, 236, 72, 153)

# Sechseck mit drei Streifen im Verlauf Cyan, Violett, Pink; s ist die Breite.
function Add-Mark($g, [single]$cx, [single]$cy, [single]$s) {
  $rect = New-Object Drawing.RectangleF ($cx - $s / 2), ($cy - $s / 2), $s, $s
  $brush = New-Object Drawing.Drawing2D.LinearGradientBrush $rect, $cyan, $pink, 35
  $blend = New-Object Drawing.Drawing2D.ColorBlend 3
  $blend.Colors = [Drawing.Color[]]@($cyan, $violet, $pink)
  $blend.Positions = [single[]]@(0, 0.5, 1)
  $brush.InterpolationColors = $blend
  $r = $s * 0.44
  $points = New-Object 'System.Collections.Generic.List[Drawing.PointF]'
  for ($i = 0; $i -lt 6; $i++) {
    $a = [Math]::PI / 3 * $i - [Math]::PI / 2
    $points.Add((New-Object Drawing.PointF ($cx + $r * [Math]::Cos($a)), ($cy + $r * [Math]::Sin($a))))
  }
  $hex = $points.ToArray()
  # weicher Schein
  for ($k = 4; $k -ge 1; $k--) {
    $glow = New-Object Drawing.Pen ([Drawing.Color]::FromArgb(22, $violet)), ($s * 0.05 * $k)
    $glow.LineJoin = 'Round'
    $g.DrawPolygon($glow, $hex)
  }
  $g.FillPolygon((New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(255, 8, 9, 20))), $hex)
  $pen = New-Object Drawing.Pen $brush, ($s * 0.05)
  $pen.LineJoin = 'Round'
  $g.DrawPolygon($pen, $hex)
  $bar = New-Object Drawing.Pen $brush, ($s * 0.065)
  $bar.StartCap = 'Round'; $bar.EndCap = 'Round'
  foreach ($x in -0.14, 0, 0.14) {
    $g.DrawLine($bar, ($cx + $s * ($x + 0.06)), ($cy - $s * 0.19), ($cx + $s * ($x - 0.06)), ($cy + $s * 0.19))
  }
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
  Add-Mark $g ($size / 2) ($size / 2) ($size * 0.8)
  $bmp.Save((Join-Path $out "icon_$size.png")); $g.Dispose(); $bmp.Dispose()
}

# Adaptives Android-Icon: Motiv bleibt innerhalb der sicheren Zone.
$bmp, $g = New-Canvas 1024 1024 ([Drawing.Color]::Transparent)
Add-Mark $g 512 512 620
$bmp.Save((Join-Path $out 'icon_foreground.png')); $g.Dispose(); $bmp.Dispose()

# Der TV-Launcher erwartet 320x180 Pixel in xhdpi.
$bmp, $g = New-Canvas 320 180 $dark
Add-Mark $g 72 90 96
$font = New-Object Drawing.Font 'Segoe UI Semibold', 27, ([Drawing.FontStyle]::Regular), ([Drawing.GraphicsUnit]::Pixel)
$g.DrawString("Denn's IPTV", $font, [Drawing.Brushes]::White, 130, 71)
$bmp.Save((Join-Path $bannerDir 'tv_banner.png')); $g.Dispose(); $bmp.Dispose()
