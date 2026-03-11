package opencj::multipart

const ContentDisposition = "Content-Disposition"

public class MultipartPart<InputStream> <: Resource {
    public let header: MIMEHeader = MIMEHeader()

    private let mr: MulitpartReader

    private let dispositionParams: HashMap<String, String> = HashMap<String, String>()
    private var isParseContentDisposition: Bool = false

    private var disposition: String = ""

    private var contentReader: ?ByteBuffer = None

    private var _isClosed: Bool = false

    prop formName: String {
        get() {
            parseContentDisposition()
            if (disposition != "form-data") {
                return ""
            }
            dispositionParams.get("name") ?? ""
        }
    }

    prop fileName: String {
        get() {
            parseContentDisposition()
            dispositionParams.get("filename") ?? ""
        }
    }

    MultipartPart(mr: MulitpartReader) {
        this.mr = mr
        populateHeaders()
    }

    func populateHeaders() {
        readMIMEHeader(mr.bufReader,)
    }

    func readMIMEHeader(r: BufferedInputStream<BufferReader>) {
        let buffer = ByteBuffer()
        while (true) {
            let isEOF = readLine(r, buffer)
            var line = buffer.bytes()
            if (line.isEmpty()) {
                break
            }
            if (isEmptyLine(line)) {
                if (isEOF) {
                    break
                }
                continue
            }

            if (isDashLine(line, mr.dashBoundary)) { // 分割线
                r.seek(SeekPosition.Current(-line.size))
                return
            }

            let hKey = getHeaderKey(line)
            if (!hKey.isEmpty()) { // 为MIME
                header.add(String.fromUtf8(hKey), String.fromUtf8(line[hKey.size + 1..]))
                if (isEOF) {
                    break
                }
                continue
            }
            // 读取内容
            let buf = ByteBuffer()
            buf.write(line)
            contentReader = buf
            if (isEndLine(line)) {
                return
            }
            while (true) {
                let isContentEOF = readLine(r, buffer)
                line = buffer.bytes()
                if (line.isEmpty()) {
                    return
                }
                if (isDashLine(line, mr.dashBoundary)) { // 分割线
                    r.seek(SeekPosition.Current(-line.size))
                    return
                }
                buf.write(line)
                if (isContentEOF) {
                    break
                }
            }
            if (isEOF) {
                break
            }
        }
    }

    private func parseContentDisposition(): Unit {
        if (isParseContentDisposition) {
            return
        }
        let v = header.get(ContentDisposition)
        let (_disposition, _dispositionParams) = parseMediaType(v)
        if (let Some(_dispositionParams) <- _dispositionParams) {
            dispositionParams.add(all: _dispositionParams)
        }
        disposition = _disposition
        isParseContentDisposition = true
    }

    func read(buf: Array<Byte>): Int64 {
        if (_isClosed) {
            throw Exception("The part has been closed")
        }
        contentReader?.read(buf) ?? 0
    }

    func readLine(r: BufferedInputStream<BufferReader>, line: ByteBuffer): Bool {
        line.clear()
        while (let Some(c) <- r.readByte()) {
            line.write(c)
            if (c == b'\n') {
                return false
            }
        }
        return true
    }

    func bytes(): Array<Byte> {
        if (_isClosed) {
            throw Exception("The part has been closed")
        }
        if (let Some(r) <- contentReader) {
            let val = r.bytes()
            if (isEndLine(val)) {
                return val[..val.size - 2]
            }
        }
        []
    }

    public func isClosed(): Bool {
        _isClosed
    }

    public func close(): Unit {
        if (_isClosed) {
            return
        }
        _isClosed = true

        dispositionParams.clear()
        header.close()
        contentReader?.clear()
        contentReader = None
    }

    ~init() {
        if (_isClosed) {
            return
        }
        _isClosed = true

        dispositionParams.clear()
        header.close()
        contentReader?.clear()
        contentReader = None
    }
}

func getHeaderKey(line: Array<Byte>): Array<Byte> {
    for (i in 0..line.size) {
        if (i > 30) {
            return []
        }
        if (line[i] == b':') {
            return line[0..i]
        }
    }
    return []
}

func isEmptyLine(line: Array<Byte>): Bool {
    line.size == 2 && line[0] == b'\r' && line[1] == b'\n'
}

func isDashLine(line: Array<Byte>, dashBoundary: Array<Byte>): Bool {
    if (line.size < dashBoundary.size) {
        return false
    }
    for (i in 0..dashBoundary.size) {
        if (line[i] != dashBoundary[i]) {
            return false
        }
    }
    return true
}

func isEndLine(line: Array<Byte>): Bool {
    line.size > 2 && line[line.size - 2] == b'\r' && line[line.size - 1] == b'\n'
}

func parseMediaType(_v: String): (String, ?HashMap<String, String>) {
    let base = if (let Some(idx) <- _v.indexOf(";")) {
        _v[..idx]
    } else {
        ""
    }
    let mediatype = base.toAsciiLower().trimAscii()

    let params = HashMap<String, String>()

    var v = _v[base.size..]
    while (true) {
        v = v.trimAsciiStart()
        if (v.isEmpty()) {
            break
        }
        let (key, value, rest) = consumeMediaParam(v)
        if (key == "") {
            if (rest.trimAsciiStart() == ";") {
                break
            }
            return (mediatype, None)
        }

        if (params.contains(key) && v != value) {
            return ("", None)
        }
        params[key] = value
        v = rest
    }

    (mediatype, params)
}

func consumeMediaParam(v: String): (String, String, String) {
    var rest = v.trimAsciiStart()
    if (rest.size == 0 || rest[0] != b';') {
        return ("", "", v)
    }

    rest = rest[1..].trimAsciiStart() // consume semicolon
    var param = ""
    (param, rest) = consumeToken(rest)
    if (param == "") {
        return ("", "", rest)
    }
    param = param.toAsciiLower()

    rest = rest.trimAsciiStart()
    if (rest.size == 0 || rest[0] != b'=') {
        return ("", "", rest)
    }
    rest = rest[1..].trimAsciiStart() // consume equals sign
    let (value, rest2) = consumeValue(rest)
    if (value == "" && rest2 == rest) {
        return ("", "", v)
    }
    rest = rest2
    return (param, value, rest)
}

func consumeToken(v: String): (String, String) {
    let notPos = indexNotTokenChar(v)
    if (notPos == -1) {
        return (v, "")
    }
    if (notPos == 0) {
        return ("", v)
    }
    return (v[..notPos], v[notPos..])
}

func indexNotTokenChar(v: String): Int64 {
    let arr = v.toRuneArray()
    for (i in 0..arr.size) {
        if (!isTokenChar(arr[i])) {
            return i
        }
    }
    -1
}

func isTokenChar(r: Rune): Bool {
    let c = UInt32(r)
    c > 0x20 && c < 0x7f && !isTSpecial(r)
}

func isTSpecial(r: Rune): Bool {
    return "()<>@,;:\\\"/[]?=".contains("${r}")
}

func consumeValue(v: String): (String, String) {
    if (v.isEmpty()) {
        return ("", "")
    }

    if (v[0] != b'"') {
        return consumeToken(v)
    }

    let builder = ByteBuffer()
    var i = 1
    while (i < v.size) {
        let r = v[i]
        if (r == b'"') {
            return (String.fromUtf8(builder.bytes()), v[i + 1..])
        }
        if (r == b'\\' && (i + 1) < v.size && isTSpecial(Rune(v[i + 1]))) {
            builder.writeByte(v[i + 1])
            i += 2
            continue
        }
        if (r == b'\r' || r == b'\n') {
            return ("", v)
        }
        builder.writeByte(r)
        i++
    }
    ("", v)
}
