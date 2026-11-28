const std = @import("std");
const zls = @import("xzls");
const Context = @import("../context.zig").Context;

test "source save and watched changes recover failed build metadata" {
    if (!std.process.can_spawn) return error.SkipZigTest;
    const allocator = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "src");
    try tmp.dir.writeFile(io, .{ .sub_path = "build.zig", .data =
        \\const std = @import("std");
        \\pub fn build(b: *std.Build) void {
        \\    const api = b.createModule(.{ .root_source_file = b.path("api.zig") });
        \\    _ = b.addModule("application", .{
        \\        .root_source_file = b.path("src/sola.zig"),
        \\        .imports = &.{.{ .name = "api", .module = api }},
        \\    });
        \\}
    });
    const source = "const api = @import(\"api\");\npub const Item = api.Thing;\n";
    try tmp.dir.writeFile(io, .{ .sub_path = "src/sola.zig", .data = source });
    try tmp.dir.writeFile(io, .{ .sub_path = "api.zig", .data = "pub const Thing = struct { value: u32 };" });
    const root = try tmp.dir.realPathFileAlloc(io, ".", allocator);
    defer allocator.free(root);
    var environment = try std.testing.environ.createMap(allocator);
    defer environment.deinit();
    var context = try Context.init();
    defer context.deinit();
    const server = context.server;
    const arena = context.arena.allocator();
    server.document_store.config.environ_map = &environment;
    const path = try std.Io.Dir.path.join(arena, &.{ root, "src/sola.zig" });
    const uri = try zls.Uri.fromPath(arena, path);
    const build_uri = try zls.Uri.fromPath(arena, try std.Io.Dir.path.join(arena, &.{ root, "build.zig" }));
    const build_source = try tmp.dir.readFileAlloc(io, "build.zig", arena, .limited(4096));
    try server.document_store.openLspSyncedDocument(build_uri, build_source);
    try server.document_store.wait_group.await(io);
    const build = server.document_store.getBuildFile(build_uri).?;

    // Model a failed initial metadata load, including the null import result
    // the user sees before the build becomes valid again.
    if (build.impl.config) |*config| config.deinit(server.allocator);
    build.impl.config = null;
    build.impl.load_failed = true;
    try server.document_store.openLspSyncedDocument(uri, source);
    const handle = server.document_store.getHandle(uri).?;
    const unresolved = try server.document_store.uriFromImportStr(arena, handle, "api");
    try std.testing.expect(unresolved == .none);
    try server.sendNotificationSync(arena, "textDocument/didSave", .{ .textDocument = .{ .uri = uri.raw } });
    try server.document_store.wait_group.await(io);
    try std.testing.expect(!build.impl.load_failed);
    const resolved = try server.document_store.uriFromImportStr(arena, handle, "api");
    try std.testing.expect(resolved == .one);

    build.impl.load_failed = true;
    try server.sendNotificationSync(arena, "workspace/didChangeWatchedFiles", .{ .changes = &.{.{
        .uri = uri.raw,
        .type = .Changed,
    }} });
    try server.document_store.wait_group.await(io);
    try std.testing.expect(!build.impl.load_failed);
}

test "build script dependency autocomplete without build evaluation" {
    const allocator = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "dep/src/deep");
    try tmp.dir.writeFile(io, .{ .sub_path = "build.zig.zon", .data =
        \\.{ .dependencies = .{ .@"helper-tools" = .{ .path = "dep" } } }
    });
    try tmp.dir.writeFile(io, .{ .sub_path = "dep/build.zig", .data =
        \\pub fn addTool() void {}
        \\pub const Options = struct {};
    });
    try tmp.dir.writeFile(io, .{ .sub_path = "dep/src/deep/root.zig", .data = "pub const runtime_only = true;" });
    const root = try tmp.dir.realPathFileAlloc(io, ".", allocator);
    defer allocator.free(root);
    const path = try std.Io.Dir.path.join(allocator, &.{ root, "build.zig" });
    defer allocator.free(path);
    const uri = try zls.Uri.fromPath(allocator, path);
    defer uri.deinit(allocator);

    var context = try Context.init();
    defer context.deinit();
    // Resolving build APIs must not depend on the compiler successfully
    // evaluating the build script that is currently being edited.
    context.server.document_store.config.zig_exe_path = null;
    const source =
        \\const helper = @import("helper-tools");
        \\const value = helper.
    ;
    try context.server.document_store.openLspSyncedDocument(uri, source);
    const result = (try context.server.sendRequestSync(context.arena.allocator(), "textDocument/completion", .{
        .textDocument = .{ .uri = uri.raw },
        .position = zls.offsets.indexToPosition(source, source.len, .@"utf-16"),
    })) orelse return error.MissingCompletions;
    const items = result.completion_list.items;
    var found_function = false;
    var found_options = false;
    for (items) |item| {
        if (std.mem.eql(u8, item.label, "addTool")) found_function = true;
        if (std.mem.eql(u8, item.label, "Options")) found_options = true;
        try std.testing.expect(!std.mem.eql(u8, item.label, "runtime_only"));
    }
    try std.testing.expect(found_function);
    try std.testing.expect(found_options);
}
