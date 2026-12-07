const eng = @import("eng");
const std = @import("std");

const LevelData = struct {
    id: []const u8,
    file: []const u8,
};

pub const GameCtx = struct {
    allocator: std.mem.Allocator,
    levels: std.ArrayList(LevelData),

    pub fn cleanup(self: *GameCtx) void {
        for (self.levels.items) |level| {
            self.allocator.free(level.id);
            self.allocator.free(level.file);
        }
        self.levels.deinit(self.allocator);
    }

    pub fn create(allocator: std.mem.Allocator, io: std.Io) !GameCtx {
        const levels = try loadLevels(allocator, io, "res/maps/maps.json");
        return .{
            .allocator = allocator,
            .levels = levels,
        };
    }

    fn loadLevels(allocator: std.mem.Allocator, io: std.Io, path: []const u8) !std.ArrayList(LevelData) {
        const file = try std.Io.Dir.cwd().openFile(io, path, .{});
        defer file.close(io);

        const metadata = try file.stat(io);
        const fileSize = metadata.size;

        var buffer: [8192]u8 = undefined;
        var fileReader = file.reader(io, &buffer);
        const bytes = try fileReader.interface.readAlloc(allocator, fileSize);
        defer allocator.free(bytes);

        const parsed = try std.json.parseFromSlice([]LevelData, allocator, bytes, .{});
        defer parsed.deinit();

        var levels = try std.ArrayList(LevelData).initCapacity(allocator, parsed.value.len);
        for (parsed.value) |levelData| {
            const ownedLevelData = LevelData{
                .id = try allocator.dupe(u8, levelData.id),
                .file = try allocator.dupe(u8, levelData.file),
            };
            try levels.append(allocator, ownedLevelData);
        }

        return levels;
    }
};
