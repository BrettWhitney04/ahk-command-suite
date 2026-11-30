#Requires AutoHotkey v2.0

; ==============================================================================
; core/Json.ahk — Pure AutoHotkey v2 JSON Parser & Serializer (RFC 8259)
;
; Sections:
;   1. Public File & String APIs (LoadFile, SaveFile, Parse, Stringify)
;   2. Recursive-Descent JSON Parser (objects, arrays, strings, escapes, numbers)
;   3. Pretty-Printing JSON Serializer (with logical key ordering)
; ==============================================================================

class Json {
    static PreferredKeyOrder := [
        "trigger", "options", "category", "description", "type", "text", "variants",
        "id", "timestamp", "company", "contact", "ticket", "email", "phone", "additional", "notes"
    ]

    static LoadFile(filePath) {
        if !FileExist(filePath)
            throw Error("JSON file not found: " filePath)
        raw := FileRead(filePath, "UTF-8")
        return this.Parse(raw)
    }

    static SaveFile(filePath, data, indent := 2) {
        jsonStr := this.Stringify(data, indent) "`n"
        SplitPath(filePath, , &dir)
        if (dir != "" && !DirExist(dir))
            DirCreate(dir)
        f := FileOpen(filePath, "w", "UTF-8-RAW")
        if !IsObject(f)
            throw Error("Could not open JSON file for writing: " filePath)
        f.Write(jsonStr)
        f.Close()
    }

    static Parse(str) {
        if (SubStr(str, 1, 1) == Chr(0xFEFF))
            str := SubStr(str, 2)
        pos := 1
        len := StrLen(str)
        val := this._ParseValue(str, &pos, len)
        this._SkipWS(str, &pos, len)
        if (pos <= len)
            throw Error("Unexpected trailing JSON content at position " pos)
        return val
    }

    static Stringify(val, indent := 2, level := 0) {
        if (val is Array)
            return this._StringifyArray(val, indent, level)
        if (val is Map)
            return this._StringifyMap(val, indent, level)
        if IsObject(val)
            return this._StringifyObj(val, indent, level)
        if (Type(val) == "Integer" || Type(val) == "Float")
            return String(val)
        return '"' this._EscapeString(String(val)) '"'
    }

    ; --- Internal Parser Helpers ---

    static _SkipWS(str, &pos, len) {
        while (pos <= len) {
            c := Ord(SubStr(str, pos, 1))
            if (c == 32 || c == 9 || c == 10 || c == 13)
                pos++
            else
                break
        }
    }

    static _ParseValue(str, &pos, len) {
        this._SkipWS(str, &pos, len)
        if (pos > len)
            throw Error("Unexpected end of JSON input")

        ch := SubStr(str, pos, 1)
        if (ch == "{")
            return this._ParseObject(str, &pos, len)
        if (ch == "[")
            return this._ParseArray(str, &pos, len)
        if (ch == '"')
            return this._ParseString(str, &pos, len)
        if (ch == "t" && SubStr(str, pos, 4) == "true") {
            pos += 4
            return true
        }
        if (ch == "f" && SubStr(str, pos, 5) == "false") {
            pos += 5
            return false
        }
        if (ch == "n" && SubStr(str, pos, 4) == "null") {
            pos += 4
            return ""
        }
        if RegExMatch(str, "A)-?(?:0|[1-9]\d*)(?:\.\d+)?(?:[eE][+-]?\d+)?", &m, pos) {
            pos += m.Len
            numStr := m[0]
            return (InStr(numStr, ".") || InStr(numStr, "e") || InStr(numStr, "E"))
                ? Float(numStr)
                : Integer(numStr)
        }
        throw Error("Invalid JSON token '" ch "' at position " pos)
    }

    static _ParseObject(str, &pos, len) {
        obj := Map()
        pos++ ; skip '{'
        this._SkipWS(str, &pos, len)
        if (pos <= len && SubStr(str, pos, 1) == "}") {
            pos++
            return obj
        }

        while (pos <= len) {
            this._SkipWS(str, &pos, len)
            if (SubStr(str, pos, 1) != '"')
                throw Error("Expected string key in JSON object at position " pos)
            key := this._ParseString(str, &pos, len)

            this._SkipWS(str, &pos, len)
            if (SubStr(str, pos, 1) != ":")
                throw Error("Expected ':' after key '" key "' at position " pos)
            pos++

            obj[key] := this._ParseValue(str, &pos, len)

            this._SkipWS(str, &pos, len)
            ch := SubStr(str, pos, 1)
            if (ch == ",") {
                pos++
                continue
            }
            if (ch == "}") {
                pos++
                return obj
            }
            throw Error("Expected ',' or '}' in JSON object at position " pos)
        }
        throw Error("Unterminated JSON object")
    }

    static _ParseArray(str, &pos, len) {
        arr := []
        pos++ ; skip '['
        this._SkipWS(str, &pos, len)
        if (pos <= len && SubStr(str, pos, 1) == "]") {
            pos++
            return arr
        }

        while (pos <= len) {
            arr.Push(this._ParseValue(str, &pos, len))
            this._SkipWS(str, &pos, len)
            ch := SubStr(str, pos, 1)
            if (ch == ",") {
                pos++
                continue
            }
            if (ch == "]") {
                pos++
                return arr
            }
            throw Error("Expected ',' or ']' in JSON array at position " pos)
        }
        throw Error("Unterminated JSON array")
    }

    static _ParseString(str, &pos, len) {
        pos++ ; skip opening '"'
        out := ""
        while (pos <= len) {
            if RegExMatch(str, 'A)[^"\\]+', &chunk, pos) {
                out .= chunk[0]
                pos += chunk.Len
            }
            if (pos > len)
                break
            ch := SubStr(str, pos, 1)
            if (ch == '"') {
                pos++
                return out
            }
            if (ch == "\") {
                pos++
                if (pos > len)
                    throw Error("Unterminated escape sequence in JSON string")
                esc := SubStr(str, pos, 1)
                pos++
                switch esc {
                    case '"': out .= '"'
                    case "\": out .= "\"
                    case "/": out .= "/"
                    case "b": out .= Chr(8)
                    case "f": out .= Chr(12)
                    case "n": out .= "`n"
                    case "r": out .= "`r"
                    case "t": out .= "`t"
                    case "u":
                        hex := SubStr(str, pos, 4)
                        if !RegExMatch(hex, "^[0-9A-Fa-f]{4}$")
                            throw Error("Invalid unicode escape \u" hex)
                        code := Integer("0x" hex)
                        pos += 4
                        ; Handle UTF-16 surrogate pairs
                        if (code >= 0xD800 && code <= 0xDBFF && SubStr(str, pos, 2) == "\u") {
                            lowHex := SubStr(str, pos + 2, 4)
                            if RegExMatch(lowHex, "^[0-9A-Fa-f]{4}$") {
                                low := Integer("0x" lowHex)
                                if (low >= 0xDC00 && low <= 0xDFFF) {
                                    code := 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00)
                                    pos += 6
                                }
                            }
                        }
                        out .= Chr(code)
                    default:
                        throw Error("Invalid JSON escape '\" esc "' at position " pos)
                }
            }
        }
        throw Error("Unterminated JSON string")
    }

    ; --- Internal Serializer Helpers ---

    static _Spaces(n) {
        s := ""
        Loop n
            s .= " "
        return s
    }

    static _EscapeString(s) {
        s := StrReplace(s, "\", "\\")
        s := StrReplace(s, '"', '\"')
        s := StrReplace(s, "`b", "\b")
        s := StrReplace(s, "`f", "\f")
        s := StrReplace(s, "`r`n", "\n")
        s := StrReplace(s, "`n", "\n")
        s := StrReplace(s, "`r", "\r")
        s := StrReplace(s, "`t", "\t")
        return s
    }

    static _StringifyArray(arr, indent, level) {
        if (arr.Length == 0)
            return "[]"
        nl := indent ? "`n" : ""
        pad := indent ? this._Spaces((level + 1) * indent) : ""
        closePad := indent ? this._Spaces(level * indent) : ""
        out := "[" nl
        for idx, item in arr {
            if (idx > 1)
                out .= "," nl
            out .= pad this.Stringify(item, indent, level + 1)
        }
        return out nl closePad "]"
    }

    static _StringifyMap(m, indent, level) {
        if (m.Count == 0)
            return "{}"
        keys := this._OrderKeys(m)
        nl := indent ? "`n" : ""
        sep := indent ? ": " : ":"
        pad := indent ? this._Spaces((level + 1) * indent) : ""
        closePad := indent ? this._Spaces(level * indent) : ""
        out := "{" nl
        for idx, k in keys {
            if (idx > 1)
                out .= "," nl
            out .= pad '"' this._EscapeString(String(k)) '"' sep this.Stringify(m[k], indent, level + 1)
        }
        return out nl closePad "}"
    }

    static _StringifyObj(obj, indent, level) {
        m := Map()
        for k, v in obj.OwnProps()
            m[k] := v
        return this._StringifyMap(m, indent, level)
    }

    static _OrderKeys(m) {
        ordered := []
        seen := Map()
        for _, pref in this.PreferredKeyOrder {
            if m.Has(pref) {
                ordered.Push(pref)
                seen[pref] := true
            }
        }
        for k in m {
            if !seen.Has(k)
                ordered.Push(k)
        }
        return ordered
    }
}
