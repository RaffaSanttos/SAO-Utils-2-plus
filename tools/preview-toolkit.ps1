param([string]$OutDir = "$PSScriptRoot\..\Packages\com.ramscan.toolkit\Images")
# Gera as imagens de preview dos widgets do Kit RAMScan (mostradas na Widget Gallery).
Add-Type -AssemblyName System.Drawing
function C($hex) { [Drawing.ColorTranslator]::FromHtml($hex) }
function B($hex) { New-Object Drawing.SolidBrush (C $hex) }
$fT = New-Object Drawing.Font "Segoe UI", 13, ([Drawing.FontStyle]::Bold)
$fB = New-Object Drawing.Font "Segoe UI", 18, ([Drawing.FontStyle]::Bold)
$fS = New-Object Drawing.Font "Segoe UI", 7
$fL = New-Object Drawing.Font "Segoe UI", 8, ([Drawing.FontStyle]::Bold)

function New-Panel($w, $h) {
    $bmp = New-Object Drawing.Bitmap $w, $h
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAliasGridFit'
    $g.Clear([Drawing.Color]::Transparent)
    $g.FillRectangle((B "#101419"), 2, 2, $w - 4, $h - 4)
    $g.DrawRectangle((New-Object Drawing.Pen (C "#4FC3F7"), 1), 2, 2, $w - 5, $h - 5)
    return @($bmp, $g)
}
function Save($p, $name) { $p[1].Dispose(); $p[0].Save((Join-Path $OutDir $name), [Drawing.Imaging.ImageFormat]::Png); $p[0].Dispose(); "ok: $name" }

# Jogos
$p = New-Panel 300 200; $g = $p[1]
$g.DrawString("JOGOS", $fT, (B "#ECEFF1"), 10, 8)
$g.DrawString("10 jogos", $fS, (B "#90A4AE"), 72, 14)
$cols = "#37474F", "#455A64", "#2E3B44", "#3E4C55", "#33414A", "#405059"
for ($i = 0; $i -lt 6; $i++) {
    $x = 10 + ($i % 3) * 94; $y = 40 + [math]::Floor($i / 3) * 76
    $g.FillRectangle((B $cols[$i]), $x, $y, 88, 41)
    $g.DrawRectangle((New-Object Drawing.Pen (C "#334FC3F7"), 1), $x, $y, 88, 41)
}
$g.DrawRectangle((New-Object Drawing.Pen (C "#4FC3F7"), 2), 10, 40, 88, 41)
$g.FillRectangle((B "#CC000000"), 10, 69, 88, 12)
$g.DrawString("▶ JOGAR", $fL, (B "#4FC3F7"), 12, 69)
Save $p "games.png"

# Rede e Disco
$p = New-Panel 220 240; $g = $p[1]
$g.DrawString("REDE", $fT, (B "#ECEFF1"), 10, 8)
$g.DrawString("18 ms", $fB, (B "#66BB6A"), 130, 4)
$g.FillRectangle((B "#1A222A"), 12, 42, 196, 36)
$pts = 0..19 | ForEach-Object { New-Object Drawing.PointF (12 + $_ * 10.3), (70 - [math]::Abs([math]::Sin($_ / 2.5)) * 22) }
$g.DrawLines((New-Object Drawing.Pen (C "#4FC3F7"), 1.5), [Drawing.PointF[]]$pts)
$g.FillRectangle((B "#1A222A"), 12, 86, 94, 32); $g.DrawString("▼ 48,2 Mbit/s", $fL, (B "#ECEFF1"), 16, 96)
$g.FillRectangle((B "#1A222A"), 114, 86, 94, 32); $g.DrawString("▲ 3,1 Mbit/s", $fL, (B "#ECEFF1"), 118, 96)
$g.DrawString("DISCOS", $fT, (B "#ECEFF1"), 10, 126)
$bars = @(@("C:", 0.62, "#4FC3F7"), @("D:", 0.93, "#FF5252"))
for ($i = 0; $i -lt 2; $i++) {
    $y = 156 + $i * 34
    $g.DrawString($bars[$i][0], $fL, (B "#ECEFF1"), 12, $y)
    $g.FillRectangle((B "#263238"), 12, $y + 16, 196, 6)
    $g.FillRectangle((B $bars[$i][2]), 12, $y + 16, [int](196 * $bars[$i][1]), 6)
}
Save $p "net.png"

# Pomodoro
$p = New-Panel 200 220; $g = $p[1]
$g.DrawString("FOCO", $fT, (B "#FF5252"), 10, 8)
$g.DrawEllipse((New-Object Drawing.Pen (C "#263238"), 7), 40, 44, 120, 120)
$g.DrawArc((New-Object Drawing.Pen (C "#FF5252"), 7), 40, 44, 120, 120, -90, 250)
$g.DrawString("17:42", $fB, (B "#ECEFF1"), 66, 88)
$g.DrawString("2 focos concluídos hoje", $fS, (B "#546E7A"), 50, 190)
Save $p "timer.png"

# Barra de HP
$p = New-Panel 260 110; $g = $p[1]
$rows = @(@("CPU", 0.78, "#66BB6A"), @("RAM", 0.45, "#FFB300"), @("Commit", 0.55, "#66BB6A"), @("GPU", 0.2, "#FF5252"))
for ($i = 0; $i -lt 4; $i++) {
    $y = 12 + $i * 23
    $g.DrawString($rows[$i][0], $fL, (B "#ECEFF1"), 10, $y)
    $g.FillRectangle((B "#263238"), 62, $y + 3, 184, 9)
    $g.FillRectangle((B $rows[$i][2]), 62, $y + 3, [int](184 * $rows[$i][1]), 9)
}
Save $p "hp-pc.png"
