package opencj::multipart

internal import std.collection.*
internal import std.io.*
internal import std.fs.*

const TempDir = "__multipart"
const bufSize = 4096

public class MulitpartReader <: Resource {
    let bufReader: BufferedInputStream<BufferReader>
    private var partsRead: Int64 = 0

    private var nl: Array<Byte> // "\r\n" or "\n" (set after seeing first boundary line)
    private var nlDashBoundary: Array<Byte> // nl + "--boundary"
    private let dashBoundaryDash: Array<Byte> // "--boundary--"
    let dashBoundary: Array<Byte> // "--boundary"

    private var _form: ?MulitpartForm = None

    private var _isClosed: Bool = false

    private var _tempDir: ?String = None

    public prop form: MulitpartForm {
        get() {
            if (let Some(form) <- _form) {
                return form
            }
            return read(-1)
        }
    }

    public mut prop tempDir: String {
        get() {
            _tempDir ?? TempDir
        }
        set(value) {
            _tempDir = value
        }
    }

    public init(input: InputStream, boundary: Array<Byte>) {
        this(input, boundary, 0) // 使用默认的内存大小限制
    }

    public init(input: InputStream, boundary: Array<Byte>, maxMemory: Int64) {
        let b = Array<Byte>(boundary.size + 6, {_ => b'-'})
        (b[0], b[1]) = (b'\r', b'\n')
        boundary.copyTo(b, 0, 4, boundary.size)

        bufReader = BufferedInputStream(BufferReader(input))
        nl = b[0..2]
        nlDashBoundary = b[..b.size - 2]
        dashBoundaryDash = b[2..]
        dashBoundary = b[2..b.size - 2]

        read(maxMemory)
    }

    public func read(_maxMemory: Int64): MulitpartForm {
        if (let Some(form) <- _form) {
            return form
        }

        if (_isClosed) {
            throw Exception("The reader has been closed")
        }

        let maxMemory = if (_maxMemory <= 0) {
            10 << 20
        } else {
            _maxMemory
        }

        let form = MulitpartForm()
        _form = form

        var numDiskFiles = 0
        var maxHeaders = 10000
        var maxMemoryBytes = maxMemory + (10 << 20)

        const mapEntryOverhead = 200
        const fileHeaderSize = 100

        if (!exists(tempDir)) { // 创建临时文件夹
            Directory.create(tempDir, recursive: true)
        }

        while (true) {
            if (let Some(p) <- nextPart()) {
                let name = p.formName
                if (name == "") {
                    continue
                }
                let filename = p.fileName
                maxMemoryBytes -= name.size
                maxMemoryBytes -= mapEntryOverhead

                if (maxMemoryBytes < 0) {
                    throw Exception("multipart: message too large")
                }

                if (filename == "") { // 为文本
                    let valueList = form._value.get(name) ?? ArrayList()
                    let value = p.bytes()
                    valueList.add(String.fromUtf8(value))
                    form._value[name] = valueList
                    continue
                }

                maxMemoryBytes -= mimeHeaderSize(p.header)
                maxMemoryBytes -= mapEntryOverhead
                maxMemoryBytes -= fileHeaderSize
                if (maxMemoryBytes < 0) {
                    throw Exception("multipart: message too large")
                }
                for ((_, v) in p.header.data) {
                    maxHeaders -= v.size
                }
                let fh = MultipartFile(filename, p.header)
                try (file = File.createTemp(tempDir)) {
                    numDiskFiles++
                    let value = p.bytes()
                    for (start in 0..value.size : bufSize) {
                        let end = min(value.size, start + bufSize)
                        file.write(value[start..end])
                    }
                    fh._tempfile = file.info.path
                    fh._size = value.size
                }
                let fileList = form._file.get(name) ?? ArrayList()
                fileList.add(fh)
                form._file[name] = fileList

                p.close()
            } else {
                break
            }
        }
        form
    }

    func nextPart(): ?MultipartPart<InputStream> {
        if (dashBoundary == [b'-', b'-']) {
            throw Exception("multipart: boundary is empty")
        }
        var expectNewPart = false
        let lineBuffer = ByteBuffer()
        while (true) {
            let isEOF = readLine(lineBuffer)
            let line = lineBuffer.bytes()
            if (isEOF && isFinalBoundary(line)) {
                return None
            }

            if (isBoundaryDelimiterLine(line)) {
                partsRead++
                return MultipartPart(this)
            }

            if (isFinalBoundary(line)) {
                // Expected EOF
                return None
            }

            if (expectNewPart) {
                throw Exception("multipart: expecting a new Part; got line ${String.fromUtf8(line)}")
            }

            if (partsRead == 0) {
                // skip line
                continue
            }

            // Consume the "\n" or "\r\n" separator between the
            // body of the previous part and the boundary line we
            // now expect will follow. (either a new part or the
            // end boundary)
            if (line == nl) {
                expectNewPart = true
                continue
            }

            throw Exception("multipart: unexpected line in next(): ${String.fromUtf8(line)}")
        }
        return None
    }

    func readLine(lineBuffer: ByteBuffer): Bool {
        lineBuffer.clear()
        while (let Some(c) <- bufReader.readByte()) {
            lineBuffer.write(c)
            if (c == b'\n') {
                return false
            }
        }
        return false
    }

    func isFinalBoundary(line: Array<Byte>): Bool {
        if (line.size < dashBoundaryDash.size || line[..dashBoundaryDash.size] != dashBoundaryDash) {
            return false
        }
        var rest = line[dashBoundaryDash.size..]
        rest = skipLWSPChar(rest)
        rest.size == 0 || rest == nl
    }

    func isBoundaryDelimiterLine(line: Array<Byte>): Bool {
        if (line.size < dashBoundary.size || line[..dashBoundary.size] != dashBoundary) {
            return false
        }
        var rest = line[dashBoundary.size..]
        rest = skipLWSPChar(rest)

        if (partsRead == 0 && rest.size == 1 && rest[0] == b'\n') {
            nl = nl[1..]
            nlDashBoundary = nlDashBoundary[1..]
        }
        rest == nl
    }

    public func isClosed(): Bool {
        _isClosed
    }

    public func close(): Unit {
        if (_isClosed) {
            return
        }
        _isClosed = true
        _form?.close()
    }

    ~init() {
        if (_isClosed) {
            return
        }
        _isClosed = true
        _form?.close()
    }
}

func mimeHeaderSize(h: MIMEHeader): Int64 {
    var size = 400
    for ((k, vs) in h.data) {
        size += k.size
        size += 200 // map entry overhead
        for (v in vs) {
            size += v.size
        }
    }
    return size
}

func skipLWSPChar(_b: Array<Byte>): Array<Byte> {
    var b = _b
    while (b.size > 0 && (b[0] == b' ' || b[0] == b'\t')) {
        b = b[1..]
    }
    return b
}
