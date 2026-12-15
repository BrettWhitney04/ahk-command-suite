#Requires AutoHotkey v2.0

; ==============================================================================
; modules/UnitConverter.ahk — Inline Unit & Storage Converter for Palette ('=')
;
; Supports expressions like:
;   = 72f to c     = 5 mi to km     = 2.5 gb to mb     = 180 lb to kg
;   = 65 mph in kph                 = 2.5 hr to min
; ==============================================================================

class UnitConverter {
    ; Alias -> {family, key, label, factor} (factor converts unit -> family base)
    static _Units := Map(
        ; Temperature (handled explicitly)
        "c", {fam: "TEMP", key: "c", label: "°C"},
        "celsius", {fam: "TEMP", key: "c", label: "°C"},
        "degc", {fam: "TEMP", key: "c", label: "°C"},
        "f", {fam: "TEMP", key: "f", label: "°F"},
        "fahrenheit", {fam: "TEMP", key: "f", label: "°F"},
        "degf", {fam: "TEMP", key: "f", label: "°F"},
        "k", {fam: "TEMP", key: "k", label: "K"},
        "kelvin", {fam: "TEMP", key: "k", label: "K"},

        ; Length (base: meters)
        "mm", {fam: "LEN", key: "mm", label: "mm", factor: 0.001},
        "cm", {fam: "LEN", key: "cm", label: "cm", factor: 0.01},
        "m",  {fam: "LEN", key: "m",  label: "m",  factor: 1.0},
        "km", {fam: "LEN", key: "km", label: "km", factor: 1000.0},
        "in", {fam: "LEN", key: "in", label: "in", factor: 0.0254},
        "inch", {fam: "LEN", key: "in", label: "in", factor: 0.0254},
        "inches", {fam: "LEN", key: "in", label: "in", factor: 0.0254},
        "ft", {fam: "LEN", key: "ft", label: "ft", factor: 0.3048},
        "foot", {fam: "LEN", key: "ft", label: "ft", factor: 0.3048},
        "feet", {fam: "LEN", key: "ft", label: "ft", factor: 0.3048},
        "yd", {fam: "LEN", key: "yd", label: "yd", factor: 0.9144},
        "mi", {fam: "LEN", key: "mi", label: "mi", factor: 1609.344},
        "mile", {fam: "LEN", key: "mi", label: "mi", factor: 1609.344},
        "miles", {fam: "LEN", key: "mi", label: "mi", factor: 1609.344},

        ; Weight / Mass (base: grams)
        "mg", {fam: "WT", key: "mg", label: "mg", factor: 0.001},
        "g",  {fam: "WT", key: "g",  label: "g",  factor: 1.0},
        "kg", {fam: "WT", key: "kg", label: "kg", factor: 1000.0},
        "oz", {fam: "WT", key: "oz", label: "oz", factor: 28.349523125},
        "lb", {fam: "WT", key: "lb", label: "lb", factor: 453.59237},
        "lbs", {fam: "WT", key: "lb", label: "lb", factor: 453.59237},
        "ton", {fam: "WT", key: "ton", label: "ton", factor: 907184.74},

        ; Volume (base: ml)
        "ml",   {fam: "VOL", key: "ml",   label: "mL",    factor: 1.0},
        "l",    {fam: "VOL", key: "l",    label: "L",     factor: 1000.0},
        "tsp",  {fam: "VOL", key: "tsp",  label: "tsp",   factor: 4.92892},
        "tbsp", {fam: "VOL", key: "tbsp", label: "tbsp",  factor: 14.7868},
        "floz", {fam: "VOL", key: "floz", label: "fl oz", factor: 29.5735},
        "cup",  {fam: "VOL", key: "cup",  label: "cup",   factor: 236.588},
        "cups", {fam: "VOL", key: "cup",  label: "cup",   factor: 236.588},
        "pt",   {fam: "VOL", key: "pt",   label: "pt",    factor: 473.176},
        "qt",   {fam: "VOL", key: "qt",   label: "qt",    factor: 946.353},
        "gal",  {fam: "VOL", key: "gal",  label: "gal",   factor: 3785.41},

        ; Data Storage (binary base = bytes, 1024^n; decimal SI factor stored too)
        "b",   {fam: "DATA", key: "b",   label: "B",   factor: 1.0,              siFactor: 1.0},
        "byte",  {fam: "DATA", key: "b", label: "B",   factor: 1.0,              siFactor: 1.0},
        "bytes", {fam: "DATA", key: "b", label: "B",   factor: 1.0,              siFactor: 1.0},
        "kb",  {fam: "DATA", key: "kb",  label: "KB",  factor: 1024.0,           siFactor: 1000.0},
        "kib", {fam: "DATA", key: "kib", label: "KiB", factor: 1024.0,           siFactor: 1024.0},
        "mb",  {fam: "DATA", key: "mb",  label: "MB",  factor: 1048576.0,        siFactor: 1000000.0},
        "mib", {fam: "DATA", key: "mib", label: "MiB", factor: 1048576.0,        siFactor: 1048576.0},
        "gb",  {fam: "DATA", key: "gb",  label: "GB",  factor: 1073741824.0,     siFactor: 1000000000.0},
        "gib", {fam: "DATA", key: "gib", label: "GiB", factor: 1073741824.0,     siFactor: 1073741824.0},
        "tb",  {fam: "DATA", key: "tb",  label: "TB",  factor: 1099511627776.0,  siFactor: 1000000000000.0},
        "tib", {fam: "DATA", key: "tib", label: "TiB", factor: 1099511627776.0,  siFactor: 1099511627776.0},
        "pb",  {fam: "DATA", key: "pb",  label: "PB",  factor: 1125899906842624.0, siFactor: 1000000000000000.0},

        ; Speed (base: m/s)
        "mps", {fam: "SPD", key: "mps", label: "m/s",  factor: 1.0},
        "mph", {fam: "SPD", key: "mph", label: "mph",  factor: 0.44704},
        "kph", {fam: "SPD", key: "kph", label: "km/h", factor: 0.2777777778},
        "kmh", {fam: "SPD", key: "kph", label: "km/h", factor: 0.2777777778},
        "kt",  {fam: "SPD", key: "kt",  label: "kt",   factor: 0.514444},

        ; Time (base: seconds)
        "ms",  {fam: "TIME", key: "ms",  label: "ms", factor: 0.001},
        "s",   {fam: "TIME", key: "s",   label: "s",  factor: 1.0},
        "sec", {fam: "TIME", key: "s",   label: "s",  factor: 1.0},
        "min", {fam: "TIME", key: "min", label: "min", factor: 60.0},
        "mins",{fam: "TIME", key: "min", label: "min", factor: 60.0},
        "hr",  {fam: "TIME", key: "hr",  label: "hr", factor: 3600.0},
        "hrs", {fam: "TIME", key: "hr",  label: "hr", factor: 3600.0},
        "hour",{fam: "TIME", key: "hr",  label: "hr", factor: 3600.0},
        "hours",{fam: "TIME", key: "hr", label: "hr", factor: 3600.0},
        "day", {fam: "TIME", key: "day", label: "day", factor: 86400.0},
        "days",{fam: "TIME", key: "day", label: "day", factor: 86400.0},
        "wk",  {fam: "TIME", key: "wk",  label: "wk",  factor: 604800.0},
        "wks", {fam: "TIME", key: "wk",  label: "wk",  factor: 604800.0}
    )

    static TryConvert(expr) {
        if !RegExMatch(Trim(expr), "i)^([+-]?(?:\d+\.?\d*|\.\d+))\s*([a-z°]+)\s+(?:to|in|->|=>)\s+([a-z°]+)$", &m)
            return 0

        val := Float(m[1])
        uFrom := StrReplace(StrLower(m[2]), "°", "")
        uTo   := StrReplace(StrLower(m[3]), "°", "")

        if (!this._Units.Has(uFrom) || !this._Units.Has(uTo))
            return 0
        fromInfo := this._Units[uFrom]
        toInfo   := this._Units[uTo]
        if (fromInfo.fam != toInfo.fam)
            return 0

        altFmt := ""
        altDisplay := ""

        if (fromInfo.fam == "TEMP") {
            ; Convert input -> Celsius -> target
            if (fromInfo.key == "c")
                cVal := val
            else if (fromInfo.key == "f")
                cVal := (val - 32.0) * 5.0 / 9.0
            else
                cVal := val - 273.15

            if (toInfo.key == "c")
                resVal := cVal
            else if (toInfo.key == "f")
                resVal := (cVal * 9.0 / 5.0) + 32.0
            else
                resVal := cVal + 273.15
        } else {
            resVal := (val * fromInfo.factor) / toInfo.factor
            if (fromInfo.fam == "DATA") {
                siVal := (val * fromInfo.siFactor) / toInfo.siFactor
                siFmt := this.FormatNumber(siVal)
                binFmt := this.FormatNumber(resVal)
                if (siFmt != binFmt) {
                    altFmt := siFmt
                    altDisplay := siFmt " " toInfo.label " (SI 1000-based)"
                }
            }
        }

        fmt := this.FormatNumber(resVal)
        return {
            value:      resVal,
            formatted:  fmt,
            display:    fmt " " toInfo.label,
            altFmt:     altFmt,
            altDisplay: altDisplay,
            family:     fromInfo.fam,
            fromDisplay: this.FormatNumber(val) " " fromInfo.label,
            toLabel:    toInfo.label
        }
    }

    static FormatNumber(num) {
        dec := (Abs(num) >= 1.0 || num == 0.0) ? 2 : 6
        s := Format("{:." dec "f}", num)
        if InStr(s, ".")
            s := RTrim(RTrim(s, "0"), ".")
        return (s == "-0") ? "0" : s
    }
}
