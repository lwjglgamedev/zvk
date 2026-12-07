const eng = @import("eng");
const game = @import("game");
const std = @import("std");
const log = std.log.scoped(.main);

pub fn main(init: std.process.Init) !void {
    const allocator = init.gpa;
    const io = init.io;

    const wndTitle = "Vulkan Book";
    var gameCtrl = try game.gctrl.GameCtrl.create(allocator, io);
    var engine = try eng.engine.Engine(game.gctrl.GameCtrl).create(allocator, io, &gameCtrl, wndTitle);
    try engine.run();
}
