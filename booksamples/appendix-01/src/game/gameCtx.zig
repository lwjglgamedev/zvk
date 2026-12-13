const eng = @import("eng");
const game = @import("mod.zig");
const std = @import("std");

pub const PlayerAnim = enum(usize) {
    IDLE = 0,
    PUSHING = 1,
    WALKING = 2,
};

const LevelData = struct {
    id: []const u8,
    file: []const u8,
};

pub const MovableItemType = enum { PLAYER, BOX };

pub const MoveDir = enum { NONE, LEFT, RIGHT, UP, DOWN };

pub const MovableItem = struct {
    col: u32,
    row: u32,
    entity: *eng.ent.Entity,
    movableItemType: MovableItemType,
    moveDir: MoveDir = .NONE,
    speed: f32 = 0.0,

    pub fn create(
        movableItemType: MovableItemType,
        entity: *eng.ent.Entity,
        col: u32,
        row: u32,
    ) MovableItem {
        return .{
            .movableItemType = movableItemType,
            .entity = entity,
            .col = col,
            .row = row,
        };
    }

    pub fn isMoving(self: *const MovableItem) bool {
        return self.moveDir != .NONE;
    }

    pub fn move(self: *MovableItem, col: u32, row: u32) void {
        self.col = col;
        self.row = row;
        self.entity.setPos(@floatFromInt(col), self.entity.pos[1], @floatFromInt(row));
        self.entity.update();
    }

    pub fn setDestination(self: *MovableItem, col: u32, row: u32, speed: f32) void {
        if (col < self.col) {
            self.moveDir = .LEFT;
        } else if (col > self.col) {
            self.moveDir = .RIGHT;
        } else if (row < self.row) {
            self.moveDir = .UP;
        } else if (row > self.row) {
            self.moveDir = .DOWN;
        }

        self.col = col;
        self.row = row;
        self.speed = speed;
    }

    pub fn update(self: *MovableItem, deltaSec: f32) void {
        if (self.moveDir == .NONE) return;

        const inc = deltaSec * self.speed;
        const pos = self.entity.pos;

        switch (self.moveDir) {
            .NONE => {},
            .LEFT => {
                var posX = pos[0] - inc;
                const dest: f32 = @floatFromInt(self.col);
                if (posX <= dest) {
                    posX = dest;
                    self.moveDir = .NONE;
                }
                self.entity.setPos(posX, pos[1], pos[2]);
            },
            .RIGHT => {
                var posX = pos[0] + inc;
                const dest: f32 = @floatFromInt(self.col);
                if (posX >= dest) {
                    posX = dest;
                    self.moveDir = .NONE;
                }
                self.entity.setPos(posX, pos[1], pos[2]);
            },
            .UP => {
                var posZ = pos[2] - inc;
                const dest: f32 = @floatFromInt(self.row);
                if (posZ <= dest) {
                    posZ = dest;
                    self.moveDir = .NONE;
                }
                self.entity.setPos(pos[0], pos[1], posZ);
            },
            .DOWN => {
                var posZ = pos[2] + inc;
                const dest: f32 = @floatFromInt(self.row);
                if (posZ >= dest) {
                    posZ = dest;
                    self.moveDir = .NONE;
                }
                self.entity.setPos(pos[0], pos[1], posZ);
            },
        }

        self.entity.update();
    }
};

pub const TileType = enum {
    WALL,
    FLOOR,
    FINISH,
};

pub const GameLevel = struct {
    allocator: std.mem.Allocator,
    levelData: LevelData,
    boxes: std.ArrayList(*MovableItem),
    player: ?*MovableItem = null,
    tiles: std.ArrayList(std.ArrayList(TileType)),

    pub fn cleanup(self: *GameLevel) void {
        for (self.tiles.items) |*row| {
            row.deinit(self.allocator);
        }
        self.tiles.deinit(self.allocator);

        for (self.boxes.items) |box| {
            self.allocator.destroy(box);
        }
        self.boxes.deinit(self.allocator);

        if (self.player) |player| {
            self.allocator.destroy(player);
            self.player = null;
        }
    }

    pub fn create(allocator: std.mem.Allocator, io: std.Io, levelData: LevelData, scene: *eng.scn.Scene) !GameLevel {
        var gameLevel = GameLevel{
            .allocator = allocator,
            .levelData = levelData,
            .boxes = .empty,
            .player = null,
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

        var row: u32 = 0;

        while (lines.next()) |line_raw| {
            const line = std.mem.trimEnd(u8, line_raw, "\r");

            var tileTypes: std.ArrayList(TileType) = .empty;

            for (line, 0..) |character, col_usize| {
                const col: u32 = @intCast(col_usize);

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

                        const playerItem = try allocator.create(MovableItem);
                        playerItem.* = .{
                            .movableItemType = .PLAYER,
                            .entity = playerEntity,
                            .col = @intCast(col),
                            .row = @intCast(row),
                        };
                        gameLevel.player = playerItem;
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

                        const boxItem = try allocator.create(MovableItem);
                        boxItem.* = .{
                            .movableItemType = .BOX,
                            .entity = boxEntity,
                            .col = @intCast(col),
                            .row = @intCast(row),
                        };
                        try gameLevel.boxes.append(allocator, boxItem);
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

    pub fn getTileType(self: *const GameLevel, col: u32, row: u32) TileType {
        const r: usize = @intCast(row);
        if (r >= self.tiles.items.len) return .WALL;

        const row_tiles = self.tiles.items[r];
        const c: usize = @intCast(col);
        if (c >= row_tiles.items.len) return .WALL;

        return row_tiles.items[c];
    }

    pub fn getBox(self: *const GameLevel, col: u32, row: u32) ?*MovableItem {
        for (self.boxes.items) |box| {
            if (box.col == col and box.row == row) return box;
        }
        return null;
    }

    pub fn moveBox(self: *GameLevel, box: *MovableItem, origCol: u32, origRow: u32, col: u32, row: u32) bool {
        var boxCol = box.col;
        var boxRow = box.row;

        if (col > origCol) {
            boxCol += 1;
        } else if (col < origCol) {
            if (boxCol == 0) return false;
            boxCol -= 1;
        } else if (row > origRow) {
            boxRow += 1;
        } else if (row < origRow) {
            if (boxRow == 0) return false;
            boxRow -= 1;
        } else {
            return false;
        }

        if (self.getTileType(boxCol, boxRow) == .WALL) return false;
        if (self.getBox(boxCol, boxRow) != null) return false;

        box.setDestination(boxCol, boxRow, game.pctrl.BOX_SPEED);
        return true;
    }

    pub fn updateBoxes(self: *GameLevel, deltaSec: f32) void {
        for (self.boxes.items) |box| {
            box.update(deltaSec);
        }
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
