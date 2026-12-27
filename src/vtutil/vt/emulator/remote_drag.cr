require "file_utils"

# Drags from programs on other machines (OSC 72 `t=k`): the files of their
# URI list are copied here and the list names the copies.
class VTUtil::Emulator
  # The most entries, files and directories included, a remote drag copies.
  private REMOTE_ENTRIES = 10_000

  # The files of a remote drag being copied: the URI list's entries, where
  # each goes, the directories by handle, the data still arriving, how many
  # entries are still to come and who waits for the new list.
  private class RemoteFetch
    getter dir : String
    getter entries : Array(String)
    getter local = {} of Int32 => String
    getter directories = Set(Int32).new
    getter handles = {} of Int32 => {String, Array(String)}
    getter data = {} of {Int32, Int32, Int32} => IO::Memory
    getter waiting = [] of Proc(Bytes?, Nil)
    property pending = 0
    property size = 0
    property count = 0

    def initialize(@dir : String, @entries : Array(String))
    end
  end

  # Whether the program offering drags runs on another machine: its machine
  # id differs from ours.
  @drag_remote = false
  @drag_fetch : RemoteFetch? = nil
  # The directory the last remote drag's files went to.
  @drag_dir : String? = nil

  # Copies the files of the URI list *data* of a remote drag here, asking
  # the program for each (`t=k`), and calls *block* with the list naming the
  # copies, nil when it fails.
  private def fetch_remote(data : Bytes, block : Bytes? ->) : Nil
    if fetch = @drag_fetch
      return fetch.waiting << block
    end
    entries = String.new(data).split('\n').map(&.rstrip('\r')).reject { |l| l.empty? || l.starts_with?('#') }
    files = entries.each_with_index.compact_map do |(uri, i)|
      parsed = URI.parse(uri) rescue nil
      {i + 1, URI.decode(parsed.path)} if parsed && parsed.scheme == "file" && !parsed.path.empty?
    end.to_a
    return block.call(data) if files.empty?
    @drag_dir.try { |old| FileUtils.rm_rf(old) }
    dir = File.join(Dir.tempdir, "vtutil-drag-#{Random::Secure.hex(8)}")
    Dir.mkdir(dir, 0o700)
    @drag_dir = dir
    fetch = RemoteFetch.new(dir, entries)
    fetch.waiting << block
    @drag_fetch = fetch
    files.each do |(index, path)|
      name = File.basename(path.rstrip('/'))
      name = "entry" if name.empty? || name == "." || name == ".."
      Dir.mkdir(File.join(dir, index.to_s))
      fetch.local[index] = File.join(dir, index.to_s, name)
      fetch.pending += 1
      dnd_send("t=k:x=#{index}")
    end
  rescue File::Error
    remote_fail("EIO")
  end

  # A chunk of the program's answer to `t=k`: a file (no `X`), a symlink
  # (`X=1`) or a directory (`X=handle`), an entry of the URI list or, with
  # `Y` and `y`, of a directory.
  private def dnd_remote_data(m : Hash(String, String), payload : String, more : Bool) : Nil
    return unless fetch = @drag_fetch
    x = m["x"]?.try(&.to_i?) || return
    parent = m["Y"]?.try(&.to_i?)
    number = m["y"]?.try(&.to_i?) || 0
    key = {x, parent || 0, number}
    bytes = dnd_decode(payload)
    fetch.size += bytes.size
    return remote_fail("EFBIG") if fetch.size > DND_LIMIT
    (fetch.data[key] ||= IO::Memory.new).write(bytes)
    return if more
    body = fetch.data.delete(key).try(&.to_slice) || Bytes.empty
    path = remote_path(fetch, x, parent, number)
    # Each entry comes once: a second would write through what the first made.
    return remote_fail("EINVAL") if path.nil? || File.symlink?(path) || File.exists?(path)
    fetch.count += 1
    return remote_fail("EMFILE") if fetch.count > REMOTE_ENTRIES
    case kind = m["X"]?.try(&.to_i?) || 0
    when 0 then File.write(path, body)
    when 1 then File.symlink(String.new(body), path)
    else
      names = String.new(body).split('\0', remove_empty: true)
      return remote_fail("EINVAL") unless kind > 1 && names.all? { |n| safe_name?(n) }
      return remote_fail("EMFILE") if fetch.handles.size >= DND_HANDLES * 16
      Dir.mkdir(path, 0o700)
      fetch.handles[kind] = {path, names}
      fetch.directories << x if parent.nil?
      fetch.pending += names.size
    end
    fetch.pending -= 1
    remote_done(fetch) if fetch.pending == 0
  rescue File::Error | IO::Error
    remote_fail("EIO")
  end

  # Where the entry goes: entry *x* of the URI list, or entry *number* of
  # directory *parent*; nil for one the drag has not.
  private def remote_path(fetch : RemoteFetch, x : Int32, parent : Int32?, number : Int32) : String?
    return fetch.local[x]? unless parent
    dir, names = fetch.handles[parent]? || return
    name = names[number - 1]? if number > 0
    File.join(dir, name) if name
  end

  # Whether *name* names an entry of its directory and nothing else.
  private def safe_name?(name : String) : Bool
    !name.in?(".", "..") && !name.includes?('/')
  end

  # Gives the waiting the URI list naming the copies.
  private def remote_done(fetch : RemoteFetch) : Nil
    @drag_fetch = nil
    list = String.build do |io|
      fetch.entries.each_with_index do |uri, i|
        if local = fetch.local[i + 1]?
          io << "file://" << URI.encode_path(local)
          io << '/' if fetch.directories.includes?(i + 1)
        else
          io << uri
        end
        io << "\r\n"
      end
    end
    fetch.waiting.each &.call(list.to_slice)
  end

  # Ends a remote drag that failed with *error*, telling the program.
  private def remote_fail(error : String) : Nil
    return unless fetch = @drag_fetch
    @drag_fetch = nil
    FileUtils.rm_rf(fetch.dir)
    @drag_dir = nil
    dnd_send("t=E", error)
    fetch.waiting.each &.call(nil)
    drag_abort
  end
end
