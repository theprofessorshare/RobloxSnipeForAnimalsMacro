#Requires AutoHotkey v2.0
#SingleInstance Force

; ============================================================
; AutoPress | Pink Glass Edition 3.0  (AutoHotkey v2)
; Keep detect.png, Icon.ico (or icon.ico/png) and bunny.png
; beside this script (or beside the compiled .exe).
; Target image: exact 27 x 24 PNG.
;
; UI is drawn with GDI+ (anti-aliased rounded shapes, translucent
; glass cards). Windows 11 22H2+ gets a real Acrylic backdrop.
; ============================================================

CoordMode "Pixel", "Screen"
CoordMode "Mouse", "Screen"
SendMode "Event"
SetMouseDelay 10

; -------------------- SETTINGS --------------------
appTitle := "AutoPress | Pink Glass"
target := A_ScriptDir "\detect.png"
targetWidth := 27
targetHeight := 24
target2 := A_ScriptDir "\detect2.png"   ; optional fallback, checked only if detect.png isn't found
target3 := A_ScriptDir "\detect3.png"   ; optional 2nd fallback, checked only if detect.png and detect2.png aren't found
matchIdx := 1
bunnyFile := A_ScriptDir "\bunny.png"

running := false
busy := false
status := "stopped"          ; stopped | running | clicking
hoverRegion := "none"        ; none | start | stop | slider
pressedRegion := ""
dragging := false
wasDown := false

moveSpeed := 3
knobRatio := moveSpeed / 20
hoverDelay := 100
clickCooldown := 100

; Saved defaults (AutoPress.ini beside the script / .exe)
iniFile := A_ScriptDir "\AutoPress.ini"
savedUntil := 0
try {
    moveSpeed := Max(0, Min(20, Integer(IniRead(iniFile, "Defaults", "MoveSpeed", moveSpeed))))
    hoverDelay := Max(0, Integer(IniRead(iniFile, "Defaults", "HoverWait", hoverDelay)))
    clickCooldown := Max(0, Integer(IniRead(iniFile, "Defaults", "ClickCooldown", clickCooldown)))
}
knobRatio := moveSpeed / 20

; Logical (96 DPI) layout
WIN_W := 560
WIN_H := 660
SL_L := 52
SL_R := 508
SL_CY := 376
S := A_ScreenDPI / 96
BMP_W := Round(WIN_W * S)
BMP_H := Round(WIN_H * S)

P(v) => Round(v * S)
Col(a, rgb) => (a << 24) | rgb

; Font (Nunito local/online, fallback Segoe UI)
customFontName := "Nunito"
customFontUrl := "https://cdn.jsdelivr.net/gh/googlefonts/nunito@main/fonts/ttf/Nunito-Bold.ttf"
localFontFile := A_ScriptDir "\font.ttf"
fontSource := ""
uiFont := LoadFontSmart(customFontName, customFontUrl, localFontFile, A_Temp "\AutoPress_CuteFont.ttf", "Segoe UI", &fontSource)

; -------------------- GDI+ --------------------
gdipToken := 0
si := Buffer(A_PtrSize = 8 ? 24 : 16, 0)
NumPut("UInt", 1, si, 0)
DllCall("gdiplus\GdiplusStartup", "Ptr*", &gdipToken, "Ptr", si, "Ptr", 0)

fontFamily := 0
if (DllCall("gdiplus\GdipCreateFontFamilyFromName", "Str", uiFont, "Ptr", 0, "Ptr*", &fontFamily, "Int") != 0) {
    fontFamily := 0
    DllCall("gdiplus\GdipCreateFontFamilyFromName", "Str", "Segoe UI", "Ptr", 0, "Ptr*", &fontFamily)
}
fontCache := Map()

bunnyImg := 0
if FileExist(bunnyFile)
    DllCall("gdiplus\GdipCreateBitmapFromFile", "Str", bunnyFile, "Ptr*", &bunnyImg)

; Off-screen premultiplied-alpha surface that we draw the whole UI on
screenDC := DllCall("user32\GetDC", "Ptr", 0, "Ptr")
memDC := DllCall("gdi32\CreateCompatibleDC", "Ptr", screenDC, "Ptr")
bi := Buffer(40, 0)
NumPut("UInt", 40, bi, 0)
NumPut("Int", BMP_W, bi, 4)
NumPut("Int", -BMP_H, bi, 8)
NumPut("UShort", 1, bi, 12)
NumPut("UShort", 32, bi, 14)
bitsPtr := 0
hBmp := DllCall("gdi32\CreateDIBSection", "Ptr", screenDC, "Ptr", bi, "UInt", 0, "Ptr*", &bitsPtr, "Ptr", 0, "UInt", 0, "Ptr")
DllCall("user32\ReleaseDC", "Ptr", 0, "Ptr", screenDC)
DllCall("gdi32\SelectObject", "Ptr", memDC, "Ptr", hBmp)

gpBitmap := 0
DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", BMP_W, "Int", BMP_H, "Int", BMP_W * 4, "Int", 0xE200B, "Ptr", bitsPtr, "Ptr*", &gpBitmap)
G := 0
DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", gpBitmap, "Ptr*", &G)
DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", G, "Int", 4)
DllCall("gdiplus\GdipSetTextRenderingHint", "Ptr", G, "Int", 4)
DllCall("gdiplus\GdipSetInterpolationMode", "Ptr", G, "Int", 7)
DllCall("gdiplus\GdipSetPixelOffsetMode", "Ptr", G, "Int", 2)
DllCall("gdiplus\GdipScaleWorldTransform", "Ptr", G, "Float", S, "Float", S, "Int", 0)

; -------------------- WINDOW --------------------
; -DPIScale: we scale by hand so the GDI+ surface and controls always line up
; +0x02000000 = WS_CLIPCHILDREN (so our painting never covers the edit boxes)
app := Gui("-DPIScale +0x02000000", appTitle)
app.BackColor := "000000"

app.SetFont("s11 Bold cFFF6FA", uiFont)
hoverInput := app.AddEdit("x" P(58) " y" P(466) " w" P(180) " h" P(24) " Center Number -E0x200 Background2E1527", hoverDelay)
cooldownInput := app.AddEdit("x" P(322) " y" P(466) " w" P(180) " h" P(24) " Center Number -E0x200 Background2E1527", clickCooldown)

app.OnEvent("Close", (*) => ExitApp())

resolvedIcon := ResolveCustomIcon(["Icon", "icon"])
if (resolvedIcon != "")
    ApplyCustomIcons(app.Hwnd, resolvedIcon)

ApplyGlass(app.Hwnd)
Render()

OnMessage(0x0F, OnPaintMsg)      ; WM_PAINT
OnMessage(0x14, OnEraseMsg)      ; WM_ERASEBKGND
OnMessage(0x20, OnSetCursorMsg)  ; WM_SETCURSOR
OnExit(Cleanup)

app.Show("w" BMP_W " h" BMP_H)
if (resolvedIcon != "")
    ApplyCustomIcons(app.Hwnd, resolvedIcon)
Invalidate()

SetTimer UITick, 16

; ============================================================
; RENDERING
; ============================================================
Render() {
    global
    DllCall("gdiplus\GdipGraphicsClear", "Ptr", G, "UInt", 0x00000000)

    white := 0xFFFFFF
    soft := 0xFFD3E8

    ; ---- window tint (pink glass over the blurred backdrop) ----
    FillRectGrad(0, 0, WIN_W, WIN_H, Col(70, 0xFF7EB8), Col(105, 0x2A1236))
    FillRectGrad(0, 0, WIN_W, 150, Col(46, white), Col(0, white))

    ; ---- header ----
    GradRound(28, 22, 52, 52, 26, Col(95, white), Col(30, 0xFF85C0))
    StrokeRound(28, 22, 52, 52, 26, Col(120, white), 1)
    FillHeart(54, 49, 1.05, Col(255, 0xFF9CCB))
    GText("AutoPress", 96, 18, 300, 38, 27, true, Col(255, white))
    GText("PINK GLASS EDITION  ·  " fontSource, 98, 56, 440, 18, 11, true, Col(190, soft))
    RoundFill(28, 96, 504, 1, 0.5, Col(60, white))

    ; ---- status card ----
    Card(24, 110, 512, 92)
    GText("MACRO STATUS", 48, 120, 300, 16, 10, true, Col(170, soft))
    if (status = "running") {
        dotRgb := 0x7CF2B0, title := "Running", sub := "Scanning the screen for detect.png  ·  F8 to stop & show"
    } else if (status = "clicking") {
        dotRgb := 0xFF5FA8, title := (matchIdx > 1) ? "Fallback " (matchIdx - 1) " match  ·  clicking" : "Match found  ·  clicking", sub := "Moving cursor & clicking target  ·  F8 to stop & show"
    } else {
        dotRgb := 0xD9B3C9, title := "Stopped", sub := "Ready  ·  press Start or F8 to run & minimize"
    }
    FillEllipse(44, 148, 28, 28, Col(55, dotRgb))
    FillEllipse(50, 154, 16, 16, Col(255, dotRgb))
    FillEllipse(53, 156, 7, 5, Col(120, white))
    GText(title, 84, 142, 420, 28, 20, true, Col(255, white))
    GText(sub, 84, 170, 430, 20, 12, false, Col(200, soft))

    ; ---- detection target card ----
    Card(24, 214, 512, 64)
    GradRound(44, 228, 36, 36, 12, Col(80, white), Col(26, 0xFF85C0))
    StrokeRound(44, 228, 36, 36, 12, Col(90, white), 1)
    StrokeEllipse(53, 237, 18, 18, Col(230, white), 1.6)
    FillEllipse(59, 243, 6, 6, Col(255, 0xFF8CC6))
    GText("detect.png", 96, 223, 300, 22, 15, true, Col(255, white))
    fbCount := (FileExist(target2) ? 1 : 0) + (FileExist(target3) ? 1 : 0)
    GText(fbCount ? "full-screen match  ·  " fbCount " fallback" (fbCount > 1 ? "s" : "") " ready" : "full-screen match  ·  optional: detect2.png, detect3.png", 96, 246, 335, 18, 12, false, Col(200, soft))
    if FileExist(target) {
        chipText := "READY", chipRgb := 0x7CF2B0
    } else {
        chipText := "MISSING", chipRgb := 0xFF7D9A
    }
    RoundFill(436, 232, 80, 28, 14, Col(50, chipRgb))
    StrokeRound(436, 232, 80, 28, 14, Col(120, chipRgb), 1)
    GText(chipText, 436, 232, 80, 28, 11, true, Col(255, chipRgb), 1)

    ; ---- speed card ----
    Card(24, 290, 512, 118)
    GText("MOUSE SPEED", 48, 302, 300, 16, 10, true, Col(170, soft))
    GText("Drag the bunny  ·  0 = instant snap  ·  20 = slowest glide", 48, 320, 400, 18, 12, false, Col(200, soft))
    GradRound(456, 300, 56, 30, 15, Col(255, 0xFF9AD0), Col(255, 0xE0559F))
    GText(moveSpeed, 456, 300, 56, 30, 16, true, Col(255, white), 1)

    RoundFill(SL_L, SL_CY - 4, SL_R - SL_L, 8, 4, Col(70, white))
    knobX := SL_L + (SL_R - SL_L) * knobRatio
    if (knobX - SL_L > 1)
        GradRound(SL_L, SL_CY - 4, Max(8, knobX - SL_L), 8, 4, Col(255, 0xFFB0DA), Col(255, 0xFF6FB5), 0)

    ksz := dragging ? 46 : 40
    Loop 4
        FillEllipse(knobX - ksz / 2 - A_Index * 2, SL_CY - ksz / 2 + 3 - A_Index, ksz + A_Index * 4, ksz + A_Index * 4, Col(14, 0x000000))
    if bunnyImg {
        DllCall("gdiplus\GdipDrawImageRect", "Ptr", G, "Ptr", bunnyImg, "Float", knobX - ksz / 2, "Float", SL_CY - ksz / 2, "Float", ksz, "Float", ksz)
    } else {
        FillEllipse(knobX - 14, SL_CY - 14, 28, 28, Col(255, white))
        StrokeEllipse(knobX - 14, SL_CY - 14, 28, 28, Col(255, 0xFF85C0), 3)
        FillEllipse(knobX - 4, SL_CY - 4, 8, 8, Col(255, 0xFF85C0))
    }

    ; ---- delay cards ----
    Card(24, 420, 248, 98)
    Card(288, 420, 248, 98)
    GText("HOVER WAIT (MS)", 44, 432, 210, 16, 10, true, Col(170, soft))
    GText("CLICK COOLDOWN (MS)", 308, 432, 210, 16, 10, true, Col(170, soft))
    RoundFill(40, 458, 216, 40, 20, Col(255, 0x2E1527))
    StrokeRound(40, 458, 216, 40, 20, Col(110, 0xFF85C0), 1)
    RoundFill(304, 458, 216, 40, 20, Col(255, 0x2E1527))
    StrokeRound(304, 458, 216, 40, 20, Col(110, 0xFF85C0), 1)

    ; ---- buttons ----
    DrawButton(24, 532, 248, 52, "start", "Start & minimize", BtnState("start"), !running)
    DrawButton(288, 532, 248, 52, "stop", "Stop & show", BtnState("stop"), true)

    DrawButton(24, 596, 512, 36, "save", (A_TickCount < savedUntil) ? "Saved!" : "Save as default", BtnState("save"), true)
    GText("F8  Start / Stop   ·   F10  Save   ·   F9  Exit", 24, 638, 512, 18, 12, false, Col(150, soft), 1)
}

BtnState(name) {
    global hoverRegion, pressedRegion
    if (hoverRegion = name && pressedRegion = name)
        return "press"
    if (hoverRegion = name)
        return "hover"
    return "none"
}

DrawButton(x, y, w, h, kind, label, state, active) {
    global G
    r := h / 2
    if (state = "press")
        y += 1
    if (kind = "start") {
        a := active ? 255 : 130
        if (state = "hover")
            c1 := 0xFFB4DE, c2 := 0xF06AB2
        else if (state = "press")
            c1 := 0xE86AAE, c2 := 0xB93B85
        else
            c1 := 0xFF9AD0, c2 := 0xE0559F
        if (state != "press") {
            Loop 4
                RoundFill(x + A_Index, y + 4 + A_Index, w - A_Index * 2, h, r, Col(a > 200 ? 16 : 8, 0xFF5FA8))
        }
        GradRound(x, y, w, h, r, Col(a, c1), Col(a, c2))
        GradRound(x + 3, y + 2, w - 6, h / 2 - 2, 12, Col(a > 200 ? 78 : 40, 0xFFFFFF), Col(0, 0xFFFFFF))
        StrokeRound(x, y, w, h, r, Col(a > 200 ? 120 : 60, 0xFFFFFF), 1)
        textCol := Col(a, 0xFFFFFF)
    } else {
        if (state = "hover")
            a1 := 64, a2 := 30
        else if (state = "press")
            a1 := 22, a2 := 10
        else
            a1 := 40, a2 := 16
        GradRound(x, y, w, h, r, Col(a1, 0xFFFFFF), Col(a2, 0xFFFFFF))
        GradRound(x + 3, y + 2, w - 6, h / 2 - 2, 12, Col(40, 0xFFFFFF), Col(0, 0xFFFFFF))
        StrokeRound(x, y, w, h, r, Col(state = "hover" ? 150 : 95, 0xFFFFFF), 1)
        textCol := Col(255, 0xFFD3E8)
    }

    tw := MeasureW(label, 15, true)
    total := 14 + 10 + tw
    sx := x + (w - total) / 2
    cy := y + h / 2
    if (kind = "start") {
        FillPoly([[sx + 1, cy - 8], [sx + 1, cy + 8], [sx + 14, cy]], textCol)
    } else {
        if (kind = "save")
            FillHeart(sx + 8, cy + 1, 0.5, textCol)
        else
            RoundFill(sx + 1, cy - 7, 14, 14, 4, textCol)
    }
    GText(label, sx + 24, y, tw + 12, h, 15, true, textCol)
}

Card(x, y, w, h, r := 22) {
    GradRound(x, y, w, h, r, Col(48, 0xFFFFFF), Col(16, 0xFFFFFF))
    StrokeRound(x, y, w, h, r, Col(72, 0xFFFFFF), 1)
}

; -------------------- GDI+ helpers --------------------
RoundPath(x, y, w, h, r) {
    path := 0
    DllCall("gdiplus\GdipCreatePath", "Int", 0, "Ptr*", &path)
    r := Min(r, w / 2, h / 2)
    d := r * 2
    DllCall("gdiplus\GdipAddPathArc", "Ptr", path, "Float", x, "Float", y, "Float", d, "Float", d, "Float", 180, "Float", 90)
    DllCall("gdiplus\GdipAddPathArc", "Ptr", path, "Float", x + w - d, "Float", y, "Float", d, "Float", d, "Float", 270, "Float", 90)
    DllCall("gdiplus\GdipAddPathArc", "Ptr", path, "Float", x + w - d, "Float", y + h - d, "Float", d, "Float", d, "Float", 0, "Float", 90)
    DllCall("gdiplus\GdipAddPathArc", "Ptr", path, "Float", x, "Float", y + h - d, "Float", d, "Float", d, "Float", 90, "Float", 90)
    DllCall("gdiplus\GdipClosePathFigure", "Ptr", path)
    return path
}

RoundFill(x, y, w, h, r, color) {
    global G
    brush := 0
    DllCall("gdiplus\GdipCreateSolidFill", "UInt", color, "Ptr*", &brush)
    path := RoundPath(x, y, w, h, r)
    DllCall("gdiplus\GdipFillPath", "Ptr", G, "Ptr", brush, "Ptr", path)
    DllCall("gdiplus\GdipDeletePath", "Ptr", path)
    DllCall("gdiplus\GdipDeleteBrush", "Ptr", brush)
}

GradRound(x, y, w, h, r, c1, c2, mode := 1) {
    global G
    rc := Buffer(16)
    NumPut("Int", Floor(x), "Int", Floor(y), "Int", Max(1, Ceil(w)), "Int", Max(1, Ceil(h)), rc)
    brush := 0
    DllCall("gdiplus\GdipCreateLineBrushFromRectI", "Ptr", rc, "UInt", c1, "UInt", c2, "Int", mode, "Int", 0, "Ptr*", &brush)
    path := RoundPath(x, y, w, h, r)
    DllCall("gdiplus\GdipFillPath", "Ptr", G, "Ptr", brush, "Ptr", path)
    DllCall("gdiplus\GdipDeletePath", "Ptr", path)
    DllCall("gdiplus\GdipDeleteBrush", "Ptr", brush)
}

FillRectGrad(x, y, w, h, c1, c2) {
    global G
    rc := Buffer(16)
    NumPut("Int", x, "Int", y, "Int", w, "Int", h, rc)
    brush := 0
    DllCall("gdiplus\GdipCreateLineBrushFromRectI", "Ptr", rc, "UInt", c1, "UInt", c2, "Int", 1, "Int", 0, "Ptr*", &brush)
    DllCall("gdiplus\GdipFillRectangle", "Ptr", G, "Ptr", brush, "Float", x, "Float", y, "Float", w, "Float", h)
    DllCall("gdiplus\GdipDeleteBrush", "Ptr", brush)
}

StrokeRound(x, y, w, h, r, color, width := 1) {
    global G
    pen := 0
    DllCall("gdiplus\GdipCreatePen1", "UInt", color, "Float", width, "Int", 2, "Ptr*", &pen)
    i := width / 2
    path := RoundPath(x + i, y + i, w - width, h - width, r - i)
    DllCall("gdiplus\GdipDrawPath", "Ptr", G, "Ptr", pen, "Ptr", path)
    DllCall("gdiplus\GdipDeletePath", "Ptr", path)
    DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
}

FillEllipse(x, y, w, h, color) {
    global G
    brush := 0
    DllCall("gdiplus\GdipCreateSolidFill", "UInt", color, "Ptr*", &brush)
    DllCall("gdiplus\GdipFillEllipse", "Ptr", G, "Ptr", brush, "Float", x, "Float", y, "Float", w, "Float", h)
    DllCall("gdiplus\GdipDeleteBrush", "Ptr", brush)
}

StrokeEllipse(x, y, w, h, color, width := 1) {
    global G
    pen := 0
    DllCall("gdiplus\GdipCreatePen1", "UInt", color, "Float", width, "Int", 2, "Ptr*", &pen)
    DllCall("gdiplus\GdipDrawEllipse", "Ptr", G, "Ptr", pen, "Float", x, "Float", y, "Float", w, "Float", h)
    DllCall("gdiplus\GdipDeletePen", "Ptr", pen)
}

FillPoly(points, color) {
    global G
    n := points.Length
    buf := Buffer(8 * n)
    for i, p in points
        NumPut("Float", p[1], "Float", p[2], buf, (i - 1) * 8)
    brush := 0
    DllCall("gdiplus\GdipCreateSolidFill", "UInt", color, "Ptr*", &brush)
    DllCall("gdiplus\GdipFillPolygon", "Ptr", G, "Ptr", brush, "Ptr", buf, "Int", n, "Int", 0)
    DllCall("gdiplus\GdipDeleteBrush", "Ptr", brush)
}

FillHeart(cx, cy, sc, color) {
    n := 56
    pts := []
    Loop n {
        t := (A_Index - 1) * 6.283185307 / n
        px := 16 * Sin(t) ** 3
        py := -(13 * Cos(t) - 5 * Cos(2 * t) - 2 * Cos(3 * t) - Cos(4 * t))
        pts.Push([cx + px * sc, cy + py * sc])
    }
    FillPoly(pts, color)
}

GetFont(size, bold) {
    global fontFamily, fontCache
    key := size "|" bold
    if fontCache.Has(key)
        return fontCache[key]
    font := 0
    for style in [bold ? 1 : 0, bold ? 0 : 1] {
        st := DllCall("gdiplus\GdipCreateFont", "Ptr", fontFamily, "Float", size, "Int", style, "Int", 2, "Ptr*", &font, "Int")
        if (st = 0 && font)
            break
        font := 0
    }
    fontCache[key] := font
    return font
}

; align: 0 left, 1 center, 2 right (vertically centered in the rect)
GText(text, x, y, w, h, size, bold, color, align := 0) {
    global G
    font := GetFont(size, bold)
    if !font
        return
    fmt := 0
    DllCall("gdiplus\GdipCreateStringFormat", "Int", 0, "UShort", 0, "Ptr*", &fmt)
    DllCall("gdiplus\GdipSetStringFormatAlign", "Ptr", fmt, "Int", align)
    DllCall("gdiplus\GdipSetStringFormatLineAlign", "Ptr", fmt, "Int", 1)
    DllCall("gdiplus\GdipSetStringFormatFlags", "Ptr", fmt, "Int", 0x1000)
    brush := 0
    DllCall("gdiplus\GdipCreateSolidFill", "UInt", color, "Ptr*", &brush)
    rc := Buffer(16)
    NumPut("Float", x, "Float", y, "Float", w, "Float", h, rc)
    DllCall("gdiplus\GdipDrawString", "Ptr", G, "Str", String(text), "Int", -1, "Ptr", font, "Ptr", rc, "Ptr", fmt, "Ptr", brush)
    DllCall("gdiplus\GdipDeleteBrush", "Ptr", brush)
    DllCall("gdiplus\GdipDeleteStringFormat", "Ptr", fmt)
}

MeasureW(text, size, bold) {
    global G
    font := GetFont(size, bold)
    if !font
        return StrLen(text) * size * 0.55
    layout := Buffer(16, 0)
    NumPut("Float", 0, "Float", 0, "Float", 2000, "Float", 200, layout)
    box := Buffer(16, 0)
    cp := 0, ln := 0
    DllCall("gdiplus\GdipMeasureString", "Ptr", G, "Str", text, "Int", -1, "Ptr", font, "Ptr", layout, "Ptr", 0, "Ptr", box, "Int*", &cp, "Int*", &ln)
    return NumGet(box, 8, "Float") - 6
}

; ============================================================
; WINDOW MESSAGES / INPUT
; ============================================================
Invalidate() {
    global app
    DllCall("user32\InvalidateRect", "Ptr", app.Hwnd, "Ptr", 0, "Int", 0)
}

OnPaintMsg(wParam, lParam, msg, hwnd) {
    global app, memDC, BMP_W, BMP_H
    if (hwnd != app.Hwnd)
        return
    ps := Buffer(A_PtrSize = 8 ? 72 : 64, 0)
    hdc := DllCall("user32\BeginPaint", "Ptr", hwnd, "Ptr", ps, "Ptr")
    DllCall("gdi32\BitBlt", "Ptr", hdc, "Int", 0, "Int", 0, "Int", BMP_W, "Int", BMP_H, "Ptr", memDC, "Int", 0, "Int", 0, "UInt", 0x00CC0020)
    DllCall("user32\EndPaint", "Ptr", hwnd, "Ptr", ps)
    return 0
}

OnEraseMsg(wParam, lParam, msg, hwnd) {
    global app
    if (hwnd = app.Hwnd)
        return 1
}

OnSetCursorMsg(wParam, lParam, msg, hwnd) {
    global app, hoverRegion, dragging
    if (hwnd != app.Hwnd || (lParam & 0xFFFF) != 1)
        return
    if (hoverRegion != "none" || dragging) {
        DllCall("user32\SetCursor", "Ptr", DllCall("user32\LoadCursorW", "Ptr", 0, "Ptr", 32649, "Ptr"))
        return 1
    }
}

HitTest(x, y) {
    global SL_L
    if (y >= 532 && y <= 584) {
        if (x >= 24 && x <= 272)
            return "start"
        if (x >= 288 && x <= 536)
            return "stop"
    }
    if (y >= 596 && y <= 632 && x >= 24 && x <= 536)
        return "save"
    if (y >= 340 && y <= 406 && x >= 24 && x <= 536)
        return "slider"
    return "none"
}

UITick() {
    global app, S, SL_L, SL_R, moveSpeed, knobRatio, hoverRegion, pressedRegion, dragging, wasDown, status
    static lastSig := ""

    if DllCall("user32\IsIconic", "Ptr", app.Hwnd, "Int") || !DllCall("user32\IsWindowVisible", "Ptr", app.Hwnd, "Int") {
        dragging := false
        pressedRegion := ""
        wasDown := GetKeyState("LButton", "P")
        return
    }

    pt := Buffer(8, 0)
    DllCall("user32\GetCursorPos", "Ptr", pt)
    DllCall("user32\ScreenToClient", "Ptr", app.Hwnd, "Ptr", pt)
    cx := NumGet(pt, 0, "Int") / S
    cy := NumGet(pt, 4, "Int") / S

    MouseGetPos , , &under
    over := (under = app.Hwnd)
    down := GetKeyState("LButton", "P")
    hit := over ? HitTest(cx, cy) : "none"

    if (down && !wasDown) {
        if (hit = "slider")
            dragging := true
        else if (hit = "start" || hit = "stop" || hit = "save")
            pressedRegion := hit
    }

    if (dragging && down) {
        knobRatio := Max(0.0, Min(1.0, (cx - SL_L) / (SL_R - SL_L)))
        moveSpeed := Round(knobRatio * 20)
    }

    fire := ""
    if (!down && wasDown) {
        if (pressedRegion != "" && pressedRegion = hit)
            fire := pressedRegion
        if dragging
            knobRatio := moveSpeed / 20
        dragging := false
        pressedRegion := ""
    }
    wasDown := down

    hoverRegion := dragging ? "slider" : hit

    sig := hoverRegion "|" pressedRegion "|" dragging "|" moveSpeed "|" Round(knobRatio * 400) "|" status "|" (A_TickCount < savedUntil)
    if (sig != lastSig) {
        lastSig := sig
        Render()
        Invalidate()
    }

    if (fire = "start")
        SetTimer(StartMacro, -1)
    else if (fire = "stop")
        SetTimer(StopMacro, -1)
    else if (fire = "save")
        SetTimer(SaveDefaults, -1)
}

; ============================================================
; GLASS / ICON
; ============================================================
ApplyGlass(hwnd) {
    try {
        v := Buffer(4, 0)
        NumPut("Int", 1, v, 0)
        DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 20, "Ptr", v.Ptr, "UInt", 4)   ; dark title bar

        build := 0
        try build := Integer(StrSplit(A_OSVersion, ".")[3])

        corner := Buffer(4, 0)
        NumPut("Int", 2, corner, 0)
        DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 33, "Ptr", corner.Ptr, "UInt", 4)  ; round corners

        if (build >= 22621) {
            ; Windows 11 22H2+: real Acrylic backdrop across the whole window
            m := Buffer(16, 0)
            NumPut("Int", -1, "Int", -1, "Int", -1, "Int", -1, m)
            DllCall("dwmapi\DwmExtendFrameIntoClientArea", "Ptr", hwnd, "Ptr", m.Ptr)
            bd := Buffer(4, 0)
            NumPut("Int", 3, bd, 0)
            DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 38, "Ptr", bd.Ptr, "UInt", 4)
        } else {
            ; Windows 10 / early Win11: acrylic accent fallback
            accent := Buffer(16, 0)
            NumPut("Int", 4, accent, 0)
            NumPut("Int", 2, accent, 4)
            NumPut("UInt", 0x70281430, accent, 8)
            data := Buffer(A_PtrSize = 8 ? 24 : 12, 0)
            NumPut("Int", 19, data, 0)
            NumPut("Ptr", accent.Ptr, data, A_PtrSize = 8 ? 8 : 4)
            NumPut("UInt", 16, data, A_PtrSize = 8 ? 16 : 8)
            DllCall("user32\SetWindowCompositionAttribute", "Ptr", hwnd, "Ptr", data.Ptr, "Int")
        }
    }
}

ResolveCustomIcon(baseNames) {
    extensions := [".ico", ".png", ".jpg", ".jpeg", ".bmp"]
    for baseName in baseNames {
        for ext in extensions {
            candidate := A_ScriptDir "\" baseName ext
            if FileExist(candidate)
                return candidate
        }
    }
    return ""
}

ApplyCustomIcons(hwnd, file) {
    if (file = "" || !FileExist(file))
        return
    try {
        TraySetIcon(file)
        hSmall := LoadAsIcon(file, 16, 16)
        hLarge := LoadAsIcon(file, 32, 32)
        if hSmall {
            SendMessage 0x80, 0, hSmall, , "ahk_id " hwnd
            SetClassIcon(hwnd, -34, hSmall)
        }
        if hLarge {
            SendMessage 0x80, 1, hLarge, , "ahk_id " hwnd
            SetClassIcon(hwnd, -14, hLarge)
        }
    }
}

LoadAsIcon(file, width, height) {
    imgType := 0
    hImg := LoadPicture(file, "w" width " h" height " Icon1", &imgType)
    if !hImg
        return 0
    if (imgType = 1)
        return hImg
    hMask := DllCall("gdi32\CreateBitmap", "Int", width, "Int", height, "UInt", 1, "UInt", 1, "Ptr", 0, "Ptr")
    if !hMask
        return 0
    iconInfoSize := (A_PtrSize = 8) ? 32 : 20
    ii := Buffer(iconInfoSize, 0)
    NumPut("Int", 1, ii, 0)
    NumPut("Ptr", hMask, ii, (A_PtrSize = 8) ? 16 : 12)
    NumPut("Ptr", hImg, ii, (A_PtrSize = 8) ? 24 : 16)
    hIcon := DllCall("user32\CreateIconIndirect", "Ptr", ii.Ptr, "Ptr")
    DllCall("gdi32\DeleteObject", "Ptr", hMask)
    return hIcon
}

SetClassIcon(hwnd, index, hIcon) {
    if (A_PtrSize = 8)
        DllCall("user32\SetClassLongPtrW", "Ptr", hwnd, "Int", index, "UPtr", hIcon, "UPtr")
    else
        DllCall("user32\SetClassLongW", "Ptr", hwnd, "Int", index, "UInt", hIcon, "UInt")
}

; ============================================================
; FONT LOADER (local font.ttf -> cached/online Nunito -> Segoe UI)
; ============================================================
LoadFontSmart(fontFamilyName, url, localFile, tempPath, fallbackFont, &sourceLabel) {
    if (localFile != "" && FileExist(localFile) && FileGetSize(localFile) >= 8192) {
        if TryRegisterFontFile(localFile) {
            sourceLabel := "FONT: " fontFamilyName " (LOCAL)"
            return fontFamilyName
        }
    }

    ; reuse a previous download so startup is instant and works offline
    if (FileExist(tempPath) && FileGetSize(tempPath) >= 8192) {
        if TryRegisterFontFile(tempPath) {
            sourceLabel := "FONT: " fontFamilyName " (CACHED)"
            return fontFamilyName
        }
    }

    if (url != "") {
        try {
            Download url, tempPath
            if FileExist(tempPath) && FileGetSize(tempPath) >= 8192 {
                if TryRegisterFontFile(tempPath) {
                    sourceLabel := "FONT: " fontFamilyName " (ONLINE)"
                    return fontFamilyName
                }
            }
        }
    }

    sourceLabel := "FONT: " fallbackFont " (FALLBACK)"
    return fallbackFont
}

TryRegisterFontFile(ttfPath) {
    try {
        added := DllCall("gdi32\AddFontResourceExW", "Str", ttfPath, "UInt", 0x10, "Ptr", 0, "Int")
        if (added > 0) {
            SendMessage 0x1D, 0, 0, , "ahk_broadcast"
            return true
        }
    }
    return false
}

; ============================================================
; MACRO CONTROL
; ============================================================
SetStatusUI(state) {
    global status
    status := state
    Render()
    Invalidate()
}

StartMacro(*) {
    global running, app, target, hoverInput, cooldownInput
    global hoverDelay, clickCooldown

    if running
        return

    if !FileExist(target) {
        ShowControlPanel()
        MsgBox "Can't find detect.png.`nPut detect.png in the same folder as AutoPress.", "Target image missing", "Icon!"
        return
    }

    hover := Trim(hoverInput.Value)
    cooldown := Trim(cooldownInput.Value)
    if (hover = "" || cooldown = "" || !IsNumber(hover) || !IsNumber(cooldown)) {
        ShowControlPanel()
        MsgBox "Enter valid numbers for both delay settings.", "Invalid settings", "Icon!"
        return
    }

    hoverDelay := Max(0, Integer(hover))
    clickCooldown := Max(0, Integer(cooldown))
    running := true
    SetStatusUI("running")
    SetTimer ScanForHand, 100

    try WinMinimize "ahk_id " app.Hwnd
}

StopMacro(*) {
    global running
    running := false
    SetTimer ScanForHand, 0
    SetStatusUI("stopped")
    ShowControlPanel()
}

ShowControlPanel() {
    global app
    try {
        if DllCall("user32\IsIconic", "Ptr", app.Hwnd, "Int")
            WinRestore "ahk_id " app.Hwnd
        app.Show()
        WinActivate "ahk_id " app.Hwnd
    }
}

ToggleMacro() {
    global running
    if running
        StopMacro()
    else
        StartMacro()
}

; -------------------- IMAGE SEARCH LOOP --------------------
ScanForHand() {
    global target, target2, target3, running, busy, moveSpeed, hoverDelay, clickCooldown, matchIdx

    if (!running || busy)
        return

    busy := true
    try {
        found := 0
        fx := 0, fy := 0
        ; detect.png first, then detect2.png, then detect3.png
        imgs := [target, target2, target3]
        for idx, img in imgs {
            if !FileExist(img)
                continue
            if ImageSearch(&fx, &fy, 0, 0, A_ScreenWidth, A_ScreenHeight, "*0 " img) {
                found := idx
                break
            }
        }

        if found {
            if !running
                return

            size := GetImageSize(imgs[found])
            matchIdx := found
            SetStatusUI("clicking")
            tx := fx + Floor(size[1] / 2)
            ty := fy + Floor(size[2] / 2)
            MouseMove tx, ty, moveSpeed

            if !running
                return

            Sleep hoverDelay
            if !running
                return

            Click
            Sleep clickCooldown

            if running
                SetStatusUI("running")
        }
    } catch as err {
        StopMacro()
        MsgBox "Macro stopped because of an error:`n" err.Message, "AutoPress error", "Iconx"
    } finally {
        busy := false
    }
}

; Reads the real pixel size of an image so any detect image can be centered on
GetImageSize(file) {
    static cache := Map()
    if cache.Has(file)
        return cache[file]
    w := 27, h := 24
    img := 0
    if (DllCall("gdiplus\GdipCreateBitmapFromFile", "Str", file, "Ptr*", &img, "Int") = 0 && img) {
        gw := 0, gh := 0
        DllCall("gdiplus\GdipGetImageWidth", "Ptr", img, "UInt*", &gw)
        DllCall("gdiplus\GdipGetImageHeight", "Ptr", img, "UInt*", &gh)
        DllCall("gdiplus\GdipDisposeImage", "Ptr", img)
        if (gw > 0 && gh > 0)
            w := gw, h := gh
    }
    cache[file] := [w, h]
    return cache[file]
}

SaveDefaults(*) {
    global app, iniFile, moveSpeed, hoverInput, cooldownInput, hoverDelay, clickCooldown, savedUntil
    hover := Trim(hoverInput.Value)
    cooldown := Trim(cooldownInput.Value)
    if (hover = "" || cooldown = "" || !IsNumber(hover) || !IsNumber(cooldown)) {
        ShowControlPanel()
        MsgBox "Enter valid numbers for both delay settings first.", "Invalid settings", "Icon!"
        return
    }
    hoverDelay := Max(0, Integer(hover))
    clickCooldown := Max(0, Integer(cooldown))
    try {
        IniWrite moveSpeed, iniFile, "Defaults", "MoveSpeed"
        IniWrite hoverDelay, iniFile, "Defaults", "HoverWait"
        IniWrite clickCooldown, iniFile, "Defaults", "ClickCooldown"
    } catch as err {
        MsgBox "Couldn't save defaults to:`n" iniFile "`n`n" err.Message, "Save failed", "Iconx"
        return
    }
    savedUntil := A_TickCount + 1600
    Render()
    Invalidate()
    if DllCall("user32\IsIconic", "Ptr", app.Hwnd, "Int")
        TrayTip "Defaults saved", "AutoPress"
}

Cleanup(*) {
    global G, gpBitmap, bunnyImg, hBmp, memDC, gdipToken
    try DllCall("gdiplus\GdipDeleteGraphics", "Ptr", G)
    try DllCall("gdiplus\GdipDisposeImage", "Ptr", gpBitmap)
    if bunnyImg
        try DllCall("gdiplus\GdipDisposeImage", "Ptr", bunnyImg)
    try DllCall("gdi32\DeleteObject", "Ptr", hBmp)
    try DllCall("gdi32\DeleteDC", "Ptr", memDC)
    try DllCall("gdiplus\GdiplusShutdown", "Ptr", gdipToken)
}

F8::ToggleMacro()
F9::ExitApp
F10::SaveDefaults()