const std = @import("std");
const zls = @import("xzls");
const Context = @import("../context.zig").Context;

test "project configuration discovers reloads and removes workspace settings" {
    const io = std.testing.io;
    const allocator = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "generated");
    try tmp.dir.writeFile(io, .{ .sub_path = "xzls.json", .data =
        \\{"Diagnostics":{"UnsafeUndefined":false},"Hover":{"ShowMemoryLayout":false},
        \\ "Overrides":[{"If":{"PathMatch":["generated/**"]},"Completion":{"Snippets":false}}]}
    });
    const root = try tmp.dir.realPathFileAlloc(io, ".", allocator);
    defer allocator.free(root);
    var context = try Context.init();
    defer context.deinit();
    const arena = context.arena.allocator();
    const server = context.server;
    const previous = server.config_manager.impl.configs.get(.lsp_configuration);
    defer server.config_manager.setConfiguration(.lsp_configuration, &previous) catch unreachable;
    try server.config_manager.setConfiguration(.lsp_configuration, &.{ .enable_build_on_save = false });
    const workspace = try zls.Uri.fromPath(arena, root);
    try server.sendNotificationSync(arena, "workspace/didChangeWorkspaceFolders", .{ .event = .{
        .added = &.{.{ .uri = workspace.raw, .name = "test" }},
        .removed = &.{},
    } });
    try std.testing.expect(!server.config_manager.config.unsafe_undefined);
    const ordinary = try zls.Uri.fromPath(arena, try std.Io.Dir.path.join(arena, &.{ root, "main.zig" }));
    const generated = try zls.Uri.fromPath(arena, try std.Io.Dir.path.join(arena, &.{ root, "generated/output.zig" }));
    try std.testing.expect((try server.configForUri(arena, ordinary)).enable_snippets);
    try std.testing.expect(!(try server.configForUri(arena, generated)).enable_snippets);
    try std.testing.expect(!(try server.configForUri(arena, ordinary)).hover_show_memory_layout);
    try tmp.dir.writeFile(io, .{ .sub_path = "xzls.json", .data = "{\"Diagnostics\":{\"UnsafeUndefined\":true}}" });
    const config_uri = try zls.Uri.fromPath(arena, try std.Io.Dir.path.join(arena, &.{ root, "xzls.json" }));
    try server.sendNotificationSync(arena, "workspace/didChangeWatchedFiles", .{ .changes = &.{.{ .uri = config_uri.raw, .type = .Changed }} });
    try std.testing.expect(server.config_manager.config.unsafe_undefined);
    try std.testing.expect((try server.configForUri(arena, generated)).enable_snippets);
    try tmp.dir.deleteFile(io, "xzls.json");
    try server.sendNotificationSync(arena, "workspace/didChangeWatchedFiles", .{ .changes = &.{.{ .uri = config_uri.raw, .type = .Deleted }} });
    try std.testing.expect(server.config_manager.config.hover_show_memory_layout);
}
