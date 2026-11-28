//! Project-local configuration and path-scoped feature settings.
const std = @import("std");
const Config = @import("Config.zig");
const configuration = @import("configuration.zig");

pub const Manager = struct {
    io: std.Io,
    allocator: std.mem.Allocator,
    arena: std.heap.ArenaAllocator,
    mutex: std.Io.Mutex = .init,
    cache: std.StringHashMapUnmanaged(Entry) = .empty,
    const Entry = struct { hash: u64, value: std.json.Value };

    pub fn init(io: std.Io, allocator: std.mem.Allocator) Manager {
        return .{ .io = io, .allocator = allocator, .arena = .init(allocator) };
    }

    pub fn deinit(self: *Manager) void {
        self.arena.deinit();
    }

    pub fn options(self: *Manager, allocator: std.mem.Allocator, file: []const u8) !configuration.UnresolvedConfig {
        try self.mutex.lock(self.io);
        defer self.mutex.unlock(self.io);
        var directories: std.ArrayList([]const u8) = .empty;
        var directory = std.Io.Dir.path.dirname(file);
        while (directory) |dir| {
            try directories.append(allocator, dir);
            directory = std.Io.Dir.path.dirname(dir);
            if (directory != null and std.mem.eql(u8, directory.?, dir)) break;
        }
        var result: configuration.UnresolvedConfig = .{};
        var i = directories.items.len;
        while (i > 0) {
            i -= 1;
            const dir = directories.items[i];
            const path = try std.Io.Dir.path.join(allocator, &.{ dir, "xzls.json" });
            const source = std.Io.Dir.cwd().readFileAlloc(self.io, path, allocator, .limited(1024 * 1024)) catch |err| switch (err) {
                error.FileNotFound, error.NotDir => continue,
                error.OutOfMemory, error.Canceled => |e| return e,
                else => return error.ConfigReadFailed,
            };
            const hash = std.hash.Wyhash.hash(0, source);
            const alloc = self.arena.allocator();
            const old = self.cache.get(path);
            const value = if (old != null and old.?.hash == hash) old.?.value else value: {
                var temporary: std.heap.ArenaAllocator = .init(self.allocator);
                defer temporary.deinit();
                const candidate = std.json.parseFromSliceLeaky(std.json.Value, temporary.allocator(), source, .{ .allocate = .alloc_always }) catch |err| switch (err) {
                    error.OutOfMemory => return error.OutOfMemory,
                    else => return error.InvalidProjectConfig,
                };
                try validate(temporary.allocator(), candidate, false);
                const parsed = try std.json.parseFromSliceLeaky(std.json.Value, alloc, source, .{ .allocate = .alloc_always });
                const entry = try self.cache.getOrPut(alloc, path);
                if (!entry.found_existing) entry.key_ptr.* = try alloc.dupe(u8, path);
                entry.value_ptr.* = .{ .hash = hash, .value = parsed };
                break :value parsed;
            };
            try apply(allocator, &result, value, dir);
            if (value.object.get("Overrides")) |rules| {
                const relative = try std.Io.Dir.path.relativeAlloc(allocator, ".", null, dir, file);
                std.mem.replaceScalar(u8, relative, '\\', '/');
                for (rules.array.items) |rule| {
                    if (matches(rule.object.get("If"), relative)) try apply(allocator, &result, rule, dir);
                }
            }
        }
        return result;
    }
};

pub const groups = @import("tools/project_config_groups.zig").groups;

pub fn flatten(allocator: std.mem.Allocator, value: std.json.Value) !std.json.Value {
    if (value != .object) return error.InvalidProjectConfig;
    var out: std.json.ObjectMap = .empty;
    var it = value.object.iterator();
    while (it.next()) |entry| {
        const key = entry.key_ptr.*;
        if (std.mem.eql(u8, key, "$schema") or std.mem.eql(u8, key, "Overrides") or std.mem.eql(u8, key, "If")) continue;
        const group = for (groups) |candidate| {
            if (std.mem.eql(u8, key, candidate.name)) break candidate;
        } else null;
        if (group) |block| {
            if (entry.value_ptr.* != .object) return error.InvalidProjectConfig;
            var fields = entry.value_ptr.object.iterator();
            while (fields.next()) |field| {
                const name = for (block.fields) |candidate| {
                    if (std.mem.eql(u8, field.key_ptr.*, candidate.name)) break candidate.option;
                } else return error.UnknownProjectOption;
                if (out.contains(name) or value.object.contains(name)) return error.DuplicateProjectOption;
                try out.put(allocator, name, field.value_ptr.*);
            }
        } else {
            if (out.contains(key)) return error.DuplicateProjectOption;
            try out.put(allocator, key, entry.value_ptr.*);
        }
    }
    return .{ .object = out };
}

fn validate(allocator: std.mem.Allocator, value: std.json.Value, allow_if: bool) anyerror!void {
    if (value == .object and !allow_if and value.object.contains("If")) return error.InvalidProjectConfig;
    const flat = try flatten(allocator, value);
    _ = std.json.parseFromValueLeaky(configuration.UnresolvedConfig, allocator, flat, .{}) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return error.InvalidProjectConfig,
    };
    if (value.object.get("If")) |condition| {
        if (condition != .object) return error.InvalidProjectConfig;
        var fields = condition.object.iterator();
        while (fields.next()) |entry| {
            if (!std.mem.eql(u8, entry.key_ptr.*, "PathMatch") and !std.mem.eql(u8, entry.key_ptr.*, "PathExclude")) return error.InvalidProjectConfig;
            if (entry.value_ptr.* != .array) return error.InvalidProjectConfig;
            for (entry.value_ptr.array.items) |pattern| if (pattern != .string) return error.InvalidProjectConfig;
        }
    }
    if (value.object.get("Overrides")) |rules| {
        if (rules != .array) return error.InvalidProjectConfig;
        for (rules.array.items) |rule| {
            if (rule != .object or rule.object.contains("Overrides")) return error.InvalidProjectConfig;
            const scoped = try flatten(allocator, rule);
            for ([_][]const u8{ "zig_exe_path", "zig_lib_path", "builtin_path", "global_cache_path", "enable_build_on_save", "build_on_save_args", "force_autofix" }) |name| {
                if (scoped.object.contains(name)) return error.InvalidScopedOption;
            }
            try validate(allocator, rule, true);
        }
    }
}

fn apply(allocator: std.mem.Allocator, result: *configuration.UnresolvedConfig, value: std.json.Value, dir: []const u8) !void {
    const flat = try flatten(allocator, value);
    var config = try std.json.parseFromValueLeaky(configuration.UnresolvedConfig, allocator, flat, .{});
    inline for (configuration.file_system_config_options) |field| {
        const path = &@field(config, field.name);
        if (path.*) |text| if (text.len != 0 and !std.Io.Dir.path.isAbsolute(text)) {
            path.* = try std.Io.Dir.path.resolveAlloc(allocator, &.{ dir, text });
        };
    }
    overlay(result, config);
}

pub fn overlay(result: anytype, config: configuration.UnresolvedConfig) void {
    inline for (@typeInfo(configuration.UnresolvedConfig).@"struct".field_names) |name| {
        if (@field(config, name)) |value| @field(result, name) = value;
    }
}

fn matches(condition: ?std.json.Value, path: []const u8) bool {
    const object = (condition orelse return true).object;
    if (object.get("PathMatch")) |patterns| {
        for (patterns.array.items) |pattern| {
            if (glob(pattern.string, path)) break;
        } else return false;
    }
    if (object.get("PathExclude")) |patterns| {
        for (patterns.array.items) |pattern| if (glob(pattern.string, path)) return false;
    }
    return true;
}

// '*' stays in one directory; '**' spans directories. Matching is anchored.
pub fn glob(pattern: []const u8, text: []const u8) bool {
    if (text.len > std.Io.Dir.max_path_bytes or pattern.len > std.Io.Dir.max_path_bytes) return false;
    if (std.mem.indexOfAny(u8, pattern, "*?") == null) return std.mem.eql(u8, pattern, text);
    var rows: [2][std.Io.Dir.max_path_bytes + 1]bool = @splat(@splat(false));
    rows[0][0] = true;
    var previous: usize = 0;
    var p: usize = 0;
    while (p < pattern.len) {
        const current = 1 - previous;
        const star = pattern[p] == '*';
        const recursive = star and p + 1 < pattern.len and pattern[p + 1] == '*';
        const directories = recursive and p + 2 < pattern.len and pattern[p + 2] == '/';
        rows[current][0] = star and rows[previous][0];
        var reachable = rows[previous][0];
        for (1..text.len + 1) |t| {
            rows[current][t] = if (directories)
                rows[previous][t] or (reachable and text[t - 1] == '/')
            else if (star)
                rows[previous][t] or (rows[current][t - 1] and (recursive or text[t - 1] != '/'))
            else
                rows[previous][t - 1] and (pattern[p] == text[t - 1] or (pattern[p] == '?' and text[t - 1] != '/'));
            reachable = reachable or rows[previous][t];
        }
        p += if (directories) @as(usize, 3) else if (recursive) @as(usize, 2) else 1;
        previous = current;
    }
    return rows[previous][text.len];
}

test "project config inherits grouped settings and path overrides" {
    const io = std.testing.io;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    var manager: Manager = .init(io, std.testing.allocator);
    defer manager.deinit();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "src/generated");
    try tmp.dir.writeFile(io, .{ .sub_path = "xzls.json", .data =
        \\{"Diagnostics":{"UnsafeUndefined":false,"Orphans":false},"Paths":{"Builtin":"generated/builtin.zig"},
        \\ "Overrides":[{"If":{"PathMatch":["src/generated/**"],"PathExclude":["**/keep.zig"]},"Diagnostics":{"EnableChecks":false}}]}
    });
    try tmp.dir.writeFile(io, .{ .sub_path = "src/xzls.json", .data = "{\"Diagnostics\":{\"Orphans\":true}}" });
    const root = try tmp.dir.realPathFileAlloc(io, ".", allocator);
    const file = try std.Io.Dir.path.join(allocator, &.{ root, "src/generated/output.zig" });
    const options = try manager.options(allocator, file);
    try std.testing.expectEqual(@as(?bool, false), options.unsafe_undefined);
    try std.testing.expectEqual(@as(?bool, true), options.orphans);
    try std.testing.expectEqual(@as(?bool, false), options.enable_checks);
    try std.testing.expectEqualStrings(try std.Io.Dir.path.join(allocator, &.{ root, "generated/builtin.zig" }), options.builtin_path.?);
    const kept = try manager.options(allocator, try std.Io.Dir.path.join(allocator, &.{ root, "src/generated/keep.zig" }));
    try std.testing.expect(kept.enable_checks == null);
    try tmp.dir.writeFile(io, .{ .sub_path = "src/xzls.json", .data = "{\"Diagnostics\":{\"Orphans\":false}}" });
    try std.testing.expectEqual(@as(?bool, false), (try manager.options(allocator, file)).orphans);
    try tmp.dir.deleteFile(io, "src/xzls.json");
    try std.testing.expectEqual(@as(?bool, false), (try manager.options(allocator, file)).orphans);
}

test "project config rejects misspelled and duplicate settings" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const allocator = arena.allocator();
    const invalid = try std.json.parseFromSliceLeaky(std.json.Value, allocator, "{\"Diagnostics\":{\"UnsafeUndefind\":false}}", .{});
    try std.testing.expectError(error.UnknownProjectOption, validate(allocator, invalid, false));
    const duplicate = try std.json.parseFromSliceLeaky(std.json.Value, allocator, "{\"unsafe_undefined\":true,\"Diagnostics\":{\"UnsafeUndefined\":false}}", .{});
    try std.testing.expectError(error.DuplicateProjectOption, validate(allocator, duplicate, false));
}

test "project config glob directory boundaries" {
    try std.testing.expect(glob("**/*.zig", "main.zig"));
    try std.testing.expect(glob("**/*.zig", "src/deep/main.zig"));
    try std.testing.expect(!glob("src/*.zig", "src/deep/main.zig"));
    try std.testing.expect(!glob("src/**", "src-other/main.zig"));
    try std.testing.expect(glob("src/?.zig", "src/a.zig"));
}
