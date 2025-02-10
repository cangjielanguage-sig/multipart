package multipart

internal import std.collection.*
internal import std.io.*
internal import std.fs.*

const TempDir = "__multipart"

public class MulitpartReader<T> <: Resource where T <: InputStream & Seekable {
    let bufReader: BufferedInputStream<T>
    private var partsRead: Int64 = 0

    private var nl: Array<Byte> // "\r\n" or "\n" (set after seeing first boundary line)
    private var nlDashBoundary: Array<Byte> // nl + "--boundary"
    private let dashBoundaryDash: Array<Byte> // "--boundary--"
    let dashBoundary: Array<Byte> // "--boundary"

    private var _form: ?MulitpartForm = None

    private var _isClosed: Bool = false

    public prop form: MulitpartForm {
        get() {
            if (let Some(form) <- _form) {
                return form
            }
            return read(-1)
        }
    }

    public init(input: T, boundary: Array<Byte>) {
        this(input, boundary, 0) // 使用默认的内存大小限制
    }

    public init(input: T, boundary: Array<Byte>, maxMemory: Int64) {
        let b = Array<Byte>(boundary.size + 6, {_ => b'-'})
        (b[0], b[1]) = (b'\r', b'\n')
        boundary.copyTo(b, 0, 4, boundary.size)

        bufReader = BufferedInputStream(input)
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

        var maxFileMemoryBytes = maxMemory
        var maxMemoryBytes = maxMemory + (10 << 20)

        const mapEntryOverhead = 200
        const fileHeaderSize = 100

        let b = ByteBuffer()
        let buffer = Array<Byte>(4096, {_ => 0})

        if (!exists(TempDir)) { // 创建临时文件夹
            Directory.create(TempDir)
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

                b.clear()
                if (filename == "") {
                    let expectReadCount = maxMemoryBytes + 1
                    while (b.length < expectReadCount) {
                        let unreadCount = expectReadCount - b.length
                        let readCount = if (unreadCount < buffer.size) {
                            p.read(buffer[..unreadCount])
                        } else {
                            p.read(buffer)
                        }
                        if (readCount == 0) { // 结束
                            break
                        }
                        b.write(buffer[..readCount])
                        maxMemoryBytes -= readCount

                        if (maxMemoryBytes < 0) {
                            throw Exception("multipart: message too large")
                        }
                    }
                    let valueList = form._value.get(name) ?? ArrayList()
                    valueList.add(String.fromUtf8(b.bytes()))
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
                var n = 0
                let expectReadCount = maxFileMemoryBytes + 1
                while (b.length < expectReadCount) {
                    let unreadCount = expectReadCount - b.length
                    let readCount = if (unreadCount < buffer.size) {
                        p.read(buffer[..unreadCount])
                    } else {
                        p.read(buffer)
                    }
                    if (readCount == 0) { // 结束
                        break
                    }
                    b.write(buffer[..readCount])
                    n += readCount
                }
                if (n > maxFileMemoryBytes) {
                    try (file = File.createTemp(TempDir)) {
                        numDiskFiles++
                        file.write(b.bytes())
                        var fileSize = b.length
                        while (true) {
                            let readCount = p.read(buffer)
                            if (readCount == 0) {
                                break
                            }
                            file.write(buffer[..readCount])
                            fileSize += readCount
                        }
                        fh._tempfile = file.info.path
                        fh._size = fileSize
                    }
                } else {
                    let content = b.bytes()
                    fh._content = content
                    fh._size = content.size
                    maxFileMemoryBytes -= n
                    maxMemoryBytes -= n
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

    func nextPart(): ?MultipartPart<T> {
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
