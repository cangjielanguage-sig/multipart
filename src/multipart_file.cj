package multipart

public class MultipartFileStream <: InputStream & Seekable & Resource {
    private let inputStream: InputStream
    private let seekable: Seekable

    private var _isClosed: Bool = false

    public prop length: Int64 {
        get() {
            return seekable.length
        }
    }

    public prop position: Int64 {
        get() {
            return seekable.position
        }
    }

    public prop remainLength: Int64 {
        get() {
            return seekable.remainLength
        }
    }

    MultipartFileStream(f: MultipartFile) {
        if (let Some(p) <- f._tempfile) {
            let reader = File(p, OpenMode.Read)
            inputStream = reader
            seekable = reader
            return
        }
        let content = f._content ?? []
        let reader = ByteBuffer(content)
        inputStream = reader
        seekable = reader
    }

    public func read(buf: Array<Byte>): Int64 {
        if (_isClosed) {
            throw Exception("The file has been closed")
        }
        inputStream.read(buf)
    }

    public func seek(sp: SeekPosition): Int64 {
        if (_isClosed) {
            throw Exception("The file has been closed")
        }
        seekable.seek(sp)
    }

    public func isClosed(): Bool {
        _isClosed
    }

    public func close(): Unit {
        if (_isClosed) {
            return
        }
        _isClosed = true

        if (inputStream is File) {
            (inputStream as File)?.close()
        } else if (inputStream is ByteBuffer) {
            (inputStream as ByteBuffer)?.clear()
        }
    }

    ~init() {
        if (_isClosed) {
            return
        }
        _isClosed = true

        if (inputStream is File) {
            (inputStream as File)?.close()
        } else if (inputStream is ByteBuffer) {
            (inputStream as ByteBuffer)?.clear()
        }
    }
}

public class MultipartFile <: Resource {
    public let filename: String
    public let header: MIMEHeader

    var _size: Int64 = 0
    var _content: ?Array<Byte> = None
    var _tempfile: ?Path = None

    private var _isClosed: Bool = false

    public prop size: Int64 {
        get() {
            _size
        }
    }

    MultipartFile(filename: String, header: MIMEHeader) {
        this.filename = filename
        this.header = header
    }

    public func open(): MultipartFileStream {
        if (_isClosed) {
            throw Exception("The file has been closed")
        }
        MultipartFileStream(this)
    }

    public func isClosed(): Bool {
        _isClosed
    }

    public func close() {
        if (_isClosed) {
            return
        }
        _isClosed = true

        _content = None
        if (let Some(p) <- _tempfile) {
            if (exists(p)) {
                remove(p)
            }
            _tempfile = None
        }
    }
}
