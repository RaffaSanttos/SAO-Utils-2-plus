param([string]$Out = "$PSScriptRoot\..\Packages\com.ramscan.widget.monitor\Images\cpu.png")
# Gallery preview for the CPU Monitor (same look as preview.ps1).
Add-Type -AssemblyName System.Drawing
$W = 280; $H = 300
$bmp = New-Object Drawing.Bitmap $W, $H
$g = [Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = 'AntiAlias'
$g.TextRenderingHint = 'AntiAliasGridFit'
function C($hex) { [Drawing.ColorTranslator]::FromHtml($hex) }
function B($hex) { New-Object Drawing.SolidBrush (C $hex) }
function Bar($x, $y, $w, $h, $ratio, $color) {
    $g.FillRectangle((B "#263238"), $x, $y, $w, $h)
    $g.FillRectangle((B $color), $x, $y, [int]($w * $ratio), $h)
}

$g.Clear([Drawing.Color]::Transparent)
$g.FillRectangle((B "#101419"), 4, 4, $W - 8, $H - 8)
$g.DrawRectangle((New-Object Drawing.Pen (C "#4FC3F7"), 1), 4, 4, $W - 9, $H - 9)

$fTitle = New-Object Drawing.Font "Segoe UI", 14, ([Drawing.FontStyle]::Bold)
$fBig = New-Object Drawing.Font "Segoe UI", 20, ([Drawing.FontStyle]::Bold)
$fSmall = New-Object Drawing.Font "Segoe UI", 7
$fLabel = New-Object Drawing.Font "Segoe UI", 7, ([Drawing.FontStyle]::Bold)

$g.DrawString("PROCESSADOR", $fTitle, (B "#ECEFF1"), 12, 12)
$g.DrawString("Xeon E5-1620 · 4 núcleos / 8 threads", $fSmall, (B "#90A4AE"), 16, 38)
$g.DrawString("62%", $fBig, (B "#4FC3F7"), 200, 8)

$g.DrawString("CPU", $fLabel, (B "#90A4AE"), 14, 56); Bar 46 59 80 6 0.62 "#4FC3F7"
$g.DrawString("CLOCK", $fLabel, (B "#90A4AE"), 140, 56); Bar 180 59 86 6 1.0 "#4FC3F7"

$tabs = "Resumo", "Processos", "Sistema"
for ($i = 0; $i -lt 3; $i++) {
    $x = 14 + $i * 84
    $g.FillRectangle((B ($(if ($i -eq 0) { "#1E3A4A" } else { "#161C22" }))), $x, 74, 82, 16)
    $g.DrawString($tabs[$i], $fSmall, (B ($(if ($i -eq 0) { "#4FC3F7" } else { "#90A4AE" }))), $x + 22, 76)
}

# history chart
$g.DrawString("HISTÓRICO", $fLabel, (B "#4FC3F7"), 14, 96)
$g.FillRectangle((B "#1A222A"), 14, 110, 252, 60)
$vals = 20, 25, 22, 30, 45, 62, 80, 95, 100, 97, 70, 55, 40, 35, 50, 66, 72, 60, 58, 62
$pts = New-Object 'System.Collections.Generic.List[Drawing.PointF]'
$pts.Add((New-Object Drawing.PointF 14, 170))
for ($i = 0; $i -lt $vals.Count; $i++) { $pts.Add((New-Object Drawing.PointF (14 + $i * 252 / ($vals.Count - 1)), (170 - $vals[$i] * 0.58))) }
$pts.Add((New-Object Drawing.PointF 266, 170))
$g.FillPolygon((New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(85, 79, 195, 247))), $pts.ToArray())
$line = $pts.GetRange(1, $vals.Count).ToArray()
$g.DrawLines((New-Object Drawing.Pen (C "#4FC3F7"), 1.5), $line)

# logical processors
$g.DrawString("THREADS LÓGICOS", $fLabel, (B "#4FC3F7"), 14, 178)
$loads = 72, 55, 90, 40, 64, 33, 98, 51
$kern = 20, 15, 30, 10, 18, 8, 25, 12
for ($i = 0; $i -lt 8; $i++) {
    $x = 14 + $i * 29 + [math]::Floor($i / 2) * 6
    $g.FillRectangle((B "#263238"), $x, 194, 24, 60)
    $h = [int](60 * $loads[$i] / 100)
    $col = $(if ($loads[$i] -ge 95) { "#FF5252" } elseif ($loads[$i] -ge 80) { "#FFB300" } else { "#4FC3F7" })
    $g.FillRectangle((B $col), $x, 254 - $h, 24, $h)
    $hk = [int](60 * $kern[$i] / 100)
    $g.FillRectangle((B "#FF8A65"), $x, 254 - $hk, 24, $hk)
    $g.DrawString("$i", $fSmall, (B "#546E7A"), $x + 8, 256)
}

# load split
Bar 14 276 252 8 0 "#4FC3F7"
$g.FillRectangle((B "#4FC3F7"), 14, 276, 110, 8)
$g.FillRectangle((B "#FF8A65"), 124, 276, 38, 8)
$g.FillRectangle((B "#FF5252"), 162, 276, 4, 8)

New-Item -ItemType Directory -Force (Split-Path $Out) | Out-Null
$bmp.Save($Out, [Drawing.Imaging.ImageFormat]::Png)
"saved: $Out"
