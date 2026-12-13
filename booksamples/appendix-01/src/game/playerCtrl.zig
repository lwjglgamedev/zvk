const eng = @import("eng");
const game = @import("mod.zig");
const std = @import("std");

pub const BOX_SPEED: f32 = 1.0;
pub const PLAYER_SPEED: f32 = 2.0;

pub const PlayerCtrl = struct {
    player: *game.gctx.MovableItem,
    playerMoving: bool,

    pub fn create(player: *game.gctx.MovableItem) PlayerCtrl {
        return .{
            .player = player,
            .playerMoving = false,
        };
    }

    pub fn input(self: *PlayerCtrl, engCtx: *eng.engine.EngCtx, gameCtx: *game.gctx.GameCtx) void {
        if (self.playerMoving) return;

        const origCol = self.player.col;
        const origRow = self.player.row;
        var col = origCol;
        var row = origRow;
        var keyPressed = false;

        const playerEntity = self.player.entity;

        if (engCtx.wnd.isKeyPressed(.left)) {
            playerEntity.resetRotation();
            playerEntity.rotateY(std.math.degreesToRadians(-90.0));
            if (origCol == 0) return;
            col -= 1;
            keyPressed = true;
        } else if (engCtx.wnd.isKeyPressed(.right)) {
            col += 1;
            keyPressed = true;
            playerEntity.resetRotation();
            playerEntity.rotateY(std.math.degreesToRadians(90.0));
        } else if (engCtx.wnd.isKeyPressed(.up)) {
            playerEntity.resetRotation();
            playerEntity.rotateY(std.math.degreesToRadians(180.0));
            if (origRow == 0) return;
            row -= 1;
            keyPressed = true;
        } else if (engCtx.wnd.isKeyPressed(.down)) {
            row += 1;
            keyPressed = true;
            playerEntity.resetRotation();
        }

        if (!keyPressed) {
            self.switchAnimation(engCtx, playerEntity, .IDLE);
            return;
        }

        const gameLevel = if (gameCtx.gameLevel) |*level| level else return;
        if (gameLevel.getTileType(col, row) == .WALL) return;

        if (gameLevel.getBox(col, row)) |box| {
            if (gameLevel.moveBox(box, origCol, origRow, col, row)) {
                self.switchAnimation(engCtx, playerEntity, .PUSHING);
                self.playerMoving = true;
                self.player.setDestination(col, row, BOX_SPEED);
                self.playSound(engCtx, "sound_foot_step");
            }
        } else {
            self.switchAnimation(engCtx, playerEntity, .WALKING);
            self.playerMoving = true;
            self.player.setDestination(col, row, PLAYER_SPEED);
            self.playSound(engCtx, "sound_foot_step");
        }
    }

    fn playSound(self: *PlayerCtrl, engCtx: *eng.engine.EngCtx, key: []const u8) void {
        _ = self;
        engCtx.soundMgr.play(key) catch |err| {
            std.log.warn("Could not play sound [{s}]: {any}", .{ key, err });
        };
    }

    fn switchAnimation(self: *PlayerCtrl, engCtx: *eng.engine.EngCtx, entity: *eng.ent.Entity, anim: game.gctx.PlayerAnim) void {
        _ = self;
        const idx = @backingInt(anim);
        if (entity.animation) |entityAnim| {
            if (entityAnim.animationIdx == idx) return;
        }
        entity.setAnimation(engCtx.io, idx, true);
    }

    pub fn update(self: *PlayerCtrl, deltaSec: f32) void {
        if (!self.playerMoving) return;
        self.player.update(deltaSec);
        self.playerMoving = self.player.isMoving();
    }
};
