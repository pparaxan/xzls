//! .xzlsignore controls additional checks, without excluding source analysis.
const std = @import("std");
const glob = @import("project_config.zig").glob;

pub fn isIgnored(io: std.Io, allocator: std.mem.Allocator, file: []const u8) !bool {
    var arena: std.heap.ArenaAllocator = .init(allocator);
    defer arena.deinit();
    const scratch = arena.allocator();
    var parents: std.ArrayList([]const u8) = .empty;
    var parent = std.Io.Dir.path.dirname(file);
    while (parent) |directory| {
        try parents.append(scratch, directory);
        parent = std.Io.Dir.path.dirname(directory);
        if (parent != null and std.mem.eql(u8, parent.?, directory)) break;
    }
    var ignored = false;
    var index = parents.items.len;
    while (index > 0) {
        index -= 1;
        const directory = parents.items[index];
        const ignore_path = try std.Io.Dir.path.join(scratch, &.{ directory, ".xzlsignore" });
        const source = std.Io.Dir.cwd().readFileAlloc(io, ignore_path, scratch, .limited(1024 * 1024)) catch |err| switch (err) {
            error.FileNotFound, error.NotDir => continue,
            else => return err,
        };
        const relative = try std.Io.Dir.path.relativeAlloc(scratch, ".", null, directory, file);
        std.mem.replaceScalar(u8, relative, '\\', '/');
        ignored = apply(source, relative, ignored);
    }
    return ignored;
}

fn apply(source: []const u8, relative: []const u8, inherited: bool) bool {
    var ignored = inherited;
    const text = if (std.mem.startsWith(u8, source, "\xef\xbb\xbf")) source[3..] else source;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        var pattern = std.mem.trim(u8, raw, " \t\r");
        if (pattern.len == 0 or pattern[0] == '#') continue;
        const negate = pattern[0] == '!';
        if (negate) pattern = pattern[1..];
        if (std.mem.startsWith(u8, pattern, "\\#") or std.mem.startsWith(u8, pattern, "\\!")) pattern = pattern[1..];
        if (matches(pattern, relative)) ignored = !negate;
    }
    return ignored;
}

fn matches(raw: []const u8, relative: []const u8) bool {
    if (raw.len == 0) return false;
    const anchored = raw[0] == '/';
    const directory_only = raw[raw.len - 1] == '/';
    const pattern = std.mem.trim(u8, raw, "/");
    if (pattern.len == 0) return false;
    const rooted = anchored or std.mem.indexOfScalar(u8, pattern, '/') != null;
    // A matched directory applies to every file below it. Check each path
    // prefix, using only the last component for unanchored basename rules.
    var start: usize = 0;
    while (start < relative.len) {
        const end = std.mem.indexOfScalarPos(u8, relative, start, '/') orelse relative.len;
        if (!(directory_only and end == relative.len)) {
            if (glob(pattern, if (rooted) relative[0..end] else relative[start..end])) return true;
        }
        if (end == relative.len) break;
        start = end + 1;
    }
    return false;
}

test "ignore rules support basenames anchored paths directories and negation" {
    try std.testing.expect(apply("# generated code\n\n*.generated.zig\r\n", "src/a.generated.zig", false));
    try std.testing.expect(apply("/generated/\n", "generated/deep/a.zig", false));
    try std.testing.expect(!apply("/generated/\n", "src/generated/a.zig", false));
    try std.testing.expect(apply("generated/\n", "src/generated/a.zig", false));
    try std.testing.expect(!apply("generated/\n", "generated-other/a.zig", false));
    try std.testing.expect(!apply("generated/\n", "generated", false));
    try std.testing.expect(apply("generated\n", "generated", false));
    try std.testing.expect(apply("src/**/*.zig\n", "src/deep/a.zig", false));
    try std.testing.expect(!apply("src/**/*.zig\n!src/keep.zig\n", "src/keep.zig", false));
    try std.testing.expect(apply("!src/keep.zig\nsrc/**/*.zig\n", "src/keep.zig", false));
    try std.testing.expect(apply("\\#literal.zig\n", "#literal.zig", false));
    try std.testing.expect(apply("\\!literal.zig\n", "!literal.zig", false));
}

test "nested ignore files inherit update and reinclude" {
    const io = std.testing.io;
    const allocator = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "src");
    try tmp.dir.writeFile(io, .{ .sub_path = ".xzlsignore", .data = "src/**\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "src/.xzlsignore", .data = "!keep.zig\n" });
    const root = try tmp.dir.realPathFileAlloc(io, ".", allocator);
    defer allocator.free(root);
    const ignored = try std.Io.Dir.path.join(allocator, &.{ root, "src/ignored.zig" });
    defer allocator.free(ignored);
    const kept = try std.Io.Dir.path.join(allocator, &.{ root, "src/keep.zig" });
    defer allocator.free(kept);
    try std.testing.expect(try isIgnored(io, allocator, ignored));
    try std.testing.expect(!try isIgnored(io, allocator, kept));
    try tmp.dir.writeFile(io, .{ .sub_path = "src/.xzlsignore", .data = "" });
    try std.testing.expect(try isIgnored(io, allocator, kept));
    try tmp.dir.deleteFile(io, ".xzlsignore");
    try std.testing.expect(!try isIgnored(io, allocator, ignored));
}
