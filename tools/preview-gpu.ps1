param([string]$Out = "$PSScriptRoot\..\Packages\com.ramscan.widget.monitor\Images\gpu.png")
# Gallery preview for the GPU Monitor (same look as preview-cpu.ps1).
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

$g.DrawString("PLACA DE VÍDEO", $fTitle, (B "#ECEFF1"), 12, 12)
$g.DrawString("Radeon R7 360 · 2 GB", $fSmall, (B "#90A4AE"), 16, 38)
$g.DrawString("78%", $fBig, (B "#4FC3F7"), 200, 8)

$g.DrawString("VRAM", $fLabel, (B "#90A4AE"), 14, 56); Bar 46 59 80 6 0.66 "#4FC3F7"
$g.DrawString("TEMP", $fLabel, (B "#90A4AE"), 140, 56); Bar 180 59 86 6 0.68 "#4FC3F7"

$tabs = "Resumo", "Processos", "Placa"
for ($i = 0; $i -lt 3; $i++) {
    $x = 14 + $i * 84
    $g.FillRectangle((B ($(if ($i -eq 0) { "#1E3A4A" } else { "#161C22" }))), $x, 74, 82, 16)
    $g.DrawString($tabs[$i], $fSmall, (B ($(if ($i -eq 0) { "#4FC3F7" } else { "#90A4AE" }))), $x + 24, 76)
}

# history chart: GPU load (area) and VRAM (line)
$g.DrawString("HISTÓRICO", $fLabel, (B "#4FC3F7"), 14, 96)
$g.FillRectangle((B "#1A222A"), 14, 110, 252, 60)
$vals = 5, 8, 6, 30, 70, 85, 92, 95, 88, 90, 94, 91, 85, 80, 86, 90, 93, 88, 80, 78
$vram = 30, 30, 31, 45, 60, 64, 66, 66, 66, 67, 67, 66, 66, 66, 66, 66, 67, 66, 66, 66
$pts = New-Object 'System.Collections.Generic.List[Drawing.PointF]'
$pts.Add((New-Object Drawing.PointF 14, 170))
for ($i = 0; $i -lt $vals.Count; $i++) { $pts.Add((New-Object Drawing.PointF (14 + $i * 252 / ($vals.Count - 1)), (170 - $vals[$i] * 0.58))) }
$pts.Add((New-Object Drawing.PointF 266, 170))
$g.FillPolygon((New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(85, 79, 195, 247))), $pts.ToArray())
$g.DrawLines((New-Object Drawing.Pen (C "#4FC3F7"), 1.5), $pts.GetRange(1, $vals.Count).ToArray())
$vp = for ($i = 0; $i -lt $vram.Count; $i++) { New-Object Drawing.PointF (14 + $i * 252 / ($vram.Count - 1)), (170 - $vram[$i] * 0.58) }
$g.DrawLines((New-Object Drawing.Pen (C "#5C6BC0"), 1.5), [Drawing.PointF[]]$vp)

# engines
$g.DrawString("MOTORES", $fLabel, (B "#4FC3F7"), 14, 178)
$eng = @(@("3D", 0.78), @("Cópia", 0.12), @("Decodificar vídeo", 0.05), @("Codificar vídeo", 0.22))
for ($i = 0; $i -lt $eng.Count; $i++) {
    $y = 194 + $i * 16
    $g.DrawString($eng[$i][0], $fSmall, (B "#90A4AE"), 14, $y)
    Bar 104 ($y + 4) 130 6 $eng[$i][1] "#4FC3F7"
    $g.DrawString(([string][int]($eng[$i][1] * 100) + "%"), $fLabel, (B "#ECEFF1"), 240, $y)
}

# video memory
$g.DrawString("MEMÓRIA DE VÍDEO", $fLabel, (B "#4FC3F7"), 14, 260)
Bar 14 276 252 8 0.66 "#4FC3F7"

New-Item -ItemType Directory -Force (Split-Path $Out) | Out-Null
$bmp.Save($Out, [Drawing.Imaging.ImageFormat]::Png)
"saved: $Out"
