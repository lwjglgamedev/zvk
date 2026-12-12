const eng = @import("eng");
const game = @import("mod.zig");
const std = @import("std");

const PlayerAnim = enum(usize) {
    IDLE = 0,
    PUSHING = 1,
    WALKING = 2,
};

const LevelData = struct {
    id: []const u8,
    file: []const u8,
};

const MovableItem = struct {};

pub const TileType = enum {
    WALL,
    FLOOR,
    FINISH,
};

pub const GameLevel = struct {
    allocator: std.mem.Allocator,
    levelData: LevelData,
    movableItems: std.ArrayList(std.ArrayList(MovableItem)),
    tiles: std.ArrayList(std.ArrayList(TileType)),

    pub fn cleanup(self: *GameLevel) void {
        for (self.tiles.items) |*row| {
            row.deinit(self.allocator);
        }
        self.tiles.deinit(self.allocator);

        for (self.movableItems.items) |*row| {
            row.deinit(self.allocator);
        }
        self.movableItems.deinit(self.allocator);
    }

    pub fn create(
        allocator: std.mem.Allocator,
        io: std.Io,
        levelData: LevelData,
        scene: *eng.scn.Scene,
    ) !GameLevel {
        var gameLevel = GameLevel{
            .allocator = allocator,
            .levelData = levelData,
            .movableItems = std.ArrayList(std.ArrayList(MovableItem)).empty,
            .tiles = std.ArrayList(std.ArrayList(TileType)).empty,
        };

        const contents = try std.Io.Dir.cwd().readFileAlloc(
            io,
            levelData.file,
            allocator,
            .limited(1024 * 1024),
        );
        defer allocator.free(contents);

        var lines = std.mem.splitScalar(u8, contents, '\n');

        var row: i32 = 0;

        while (lines.next()) |line_raw| {
            const line = std.mem.trimEnd(u8, line_raw, "\r");

            var tileTypes: std.ArrayList(TileType) = .empty;

            for (line, 0..) |character, col_usize| {
                const col: i32 = @intCast(col_usize);

                var tileType: TileType = .FLOOR;
                var tileModelId: []const u8 = game.gctrl.FLOOR_MODEL_ID;

                switch (character) {
                    '*' => {
                        tileType = .WALL;
                        tileModelId = game.gctrl.WALL_MODEL_ID;
                    },
                    'F' => {
                        tileType = .FINISH;
                    },
                    'P' => {
                        tileType = .FLOOR;
                        const playerEntity = try eng.ent.Entity.create(
                            allocator,
                            "player",
                            game.gctrl.PLAYER_MODEL_ID,
                        );
                        playerEntity.setPos(@floatFromInt(col), 0.0, @floatFromInt(row));
                        playerEntity.setAnimation(io, @backingInt(PlayerAnim.IDLE), true);
                        playerEntity.update();
                        try scene.addEntity(allocator, playerEntity);
                    },
                    '#' => {
                        tileType = .FLOOR;

                        const boxName = try std.fmt.allocPrint(
                            allocator,
                            "box_{d}_{d}",
                            .{ row, col },
                        );
                        defer allocator.free(boxName);

                        const boxEntity = try eng.ent.Entity.create(
                            allocator,
                            boxName,
                            game.gctrl.BOX_MODEL_ID,
                        );
                        boxEntity.setPos(@floatFromInt(col), 0.0, @floatFromInt(row));
                        boxEntity.update();
                        try scene.addEntity(allocator, boxEntity);
                    },
                    else => {
                        tileType = .FLOOR;
                    },
                }

                const mapEntityName = try std.fmt.allocPrint(
                    allocator,
                    "map_entity_{d}_{d}",
                    .{ row, col },
                );
                defer allocator.free(mapEntityName);

                const mapEntity = try eng.ent.Entity.create(
                    allocator,
                    mapEntityName,
                    tileModelId,
                );
                mapEntity.setPos(@floatFromInt(col), 0.0, @floatFromInt(row));
                mapEntity.update();
                try scene.addEntity(allocator, mapEntity);

                try tileTypes.append(allocator, tileType);
            }

            try gameLevel.tiles.append(allocator, tileTypes);
            row += 1;
        }
        return gameLevel;
    }

    pub fn getLevelData(self: *const GameLevel) LevelData {
        return self.levelData;
    }

    pub fn getMovableItems(self: *GameLevel) []MovableItem {
        return self.movableItems.items;
    }

    pub fn getTileType(
        self: *const GameLevel,
        col: i32,
        row: i32,
    ) TileType {
        if (row < 0 or row >= self.tiles.items.len) {
            return .WALL;
        }

        const row_tiles = self.tiles.items[@intCast(row)];

        if (col < 0 or col >= row_tiles.items.len) {
            return .WALL;
        }

        return row_tiles.items[@intCast(col)];
    }
};

pub const GameCtx = struct {
    allocator: std.mem.Allocator,
    gameLevel: ?GameLevel,
    levels: std.ArrayList(LevelData),

    pub fn cleanup(self: *GameCtx) void {
        for (self.levels.items) |level| {
            self.allocator.free(level.id);
            self.allocator.free(level.file);
        }
        self.levels.deinit(self.allocator);
        if (self.gameLevel) |*gameLevel| {
            gameLevel.cleanup();
        }
    }

    pub fn create(allocator: std.mem.Allocator, io: std.Io) !GameCtx {
        const levels = try loadLevels(allocator, io, "res/maps/maps.json");
        return .{
            .allocator = allocator,
            .gameLevel = null,
            .levels = levels,
        };
    }

    pub fn loadLevel(self: *GameCtx, io: std.Io, scene: *eng.scn.Scene, levelPos: usize) !void {
        if (self.gameLevel) |*gameLevel| {
            gameLevel.cleanup();
            self.gameLevel = null;
        }
        if (levelPos >= self.levels.items.len) {
            return error.LevelNotFound;
        }
        const levelData = self.levels.items[levelPos];
        const gameLevel = try GameLevel.create(self.allocator, io, levelData, scene);
        self.gameLevel = gameLevel;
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
