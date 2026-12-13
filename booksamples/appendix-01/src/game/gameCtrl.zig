const eng = @import("eng");
const game = @import("mod.zig");
const sdl3 = @import("sdl3");
const std = @import("std");
const zm = @import("zmath");
const zgui = @import("zgui");
const zstbi = @import("zstbi");

pub const BOX_MODEL_ID = "box-model";
pub const FLOOR_MODEL_ID = "floor-model";
pub const PLAYER_MODEL_ID = "player-model";
pub const WALL_MODEL_ID = "wall-model";

pub const GameCtrl = struct {
    lightAngle: f32 = 90.0,

    animCtrl: game.actrl.AnimCtrl,
    gameCtx: game.gctx.GameCtx,
    playerCtrl: ?game.pctrl.PlayerCtrl = null,

    pub fn create(allocator: std.mem.Allocator, io: std.Io) !GameCtrl {
        const animCtrl = game.actrl.AnimCtrl.create(allocator);
        const gameCtx = try game.gctx.GameCtx.create(allocator, io);

        return .{
            .animCtrl = animCtrl,
            .gameCtx = gameCtx,
        };
    }

    pub fn cleanup(self: *GameCtrl) void {
        self.animCtrl.cleanup();
        self.gameCtx.cleanup();
    }

    pub fn init(self: *GameCtrl, engCtx: *eng.engine.EngCtx, arenaAlloc: std.mem.Allocator) !eng.engine.InitData {
        const playerModel = try eng.mdata.loadModel(arenaAlloc, engCtx.io, "res/models/player/player-model.json");
        const floorModel = try eng.mdata.loadModel(arenaAlloc, engCtx.io, "res/models/floor/floor-model.json");
        const wallModel = try eng.mdata.loadModel(arenaAlloc, engCtx.io, "res/models/wall/wall-model.json");
        const boxModel = try eng.mdata.loadModel(arenaAlloc, engCtx.io, "res/models/box/box-model.json");

        const models = try arenaAlloc.dupe(eng.mdata.ModelData, &[_]eng.mdata.ModelData{
            playerModel,
            floorModel,
            wallModel,
            boxModel,
        });

        try self.animCtrl.addModel(playerModel.id, playerModel.animations.items);

        var materials = try std.ArrayList(eng.mdata.MaterialData).initCapacity(arenaAlloc, 1);

        const playerMaterials = try eng.mdata.loadMaterials(arenaAlloc, engCtx.io, "res/models/player/player-model-mat.json");
        try materials.appendSlice(arenaAlloc, playerMaterials.items);
        const floorMaterials = try eng.mdata.loadMaterials(arenaAlloc, engCtx.io, "res/models/floor/floor-model-mat.json");
        try materials.appendSlice(arenaAlloc, floorMaterials.items);
        const wallMaterials = try eng.mdata.loadMaterials(arenaAlloc, engCtx.io, "res/models/wall/wall-model-mat.json");
        try materials.appendSlice(arenaAlloc, wallMaterials.items);
        const boxMaterials = try eng.mdata.loadMaterials(arenaAlloc, engCtx.io, "res/models/box/box-model-mat.json");
        try materials.appendSlice(arenaAlloc, boxMaterials.items);

        try engCtx.soundMgr.addSound("sound_select", "res/sounds/confirmation_001.wav");
        try engCtx.soundMgr.addSound("sound_foot_step", "res/sounds/footstep04.wav");
        try engCtx.soundMgr.addSound("sound_box_finish", "res/sounds/switch_003.wav");

        // TODO: Temporrary level loading
        try self.gameCtx.loadLevel(engCtx.io, &engCtx.scene, 0);
        const player = self.gameCtx.gameLevel.?.player.?;
        self.playerCtrl = game.pctrl.PlayerCtrl.create(player);

        var viewData = &engCtx.scene.camera.viewData;
        viewData.pos = zm.Vec{ 8.0, 8.0, 12.0, 0.0 };
        viewData.addRotation(std.math.degreesToRadians(-45), std.math.degreesToRadians(0));

        engCtx.scene.ambientLight = zm.Vec{ 1.0, 1.0, 1.0, 0.6 };

        const dirLight = eng.scn.Light{
            .color = zm.Vec{ 1.0, 1.0, 1.0, 1.0 },
            .directional = true,
            .intensity = 10.0,
            .pos = zm.Vec{
                0.0,
                -std.math.sin(std.math.degreesToRadians(self.lightAngle)),
                -std.math.cos(std.math.degreesToRadians(self.lightAngle)),
                0.0,
            },
        };
        try engCtx.scene.addLight(engCtx.allocator, dirLight);

        return .{ .models = models, .materials = materials };
    }

    fn handleGui(self: *GameCtrl, engCtx: *eng.engine.EngCtx) !bool {
        const scene = &engCtx.scene;
        const mouseState = engCtx.wnd.mouseState;
        zgui.io.addMousePositionEvent(mouseState.x, mouseState.y);
        zgui.io.addMouseButtonEvent(zgui.MouseButton.left, mouseState.flags.left);
        zgui.io.addMouseButtonEvent(zgui.MouseButton.middle, mouseState.flags.middle);
        zgui.io.addMouseButtonEvent(zgui.MouseButton.right, mouseState.flags.right);

        var open = true;
        zgui.newFrame();
        zgui.setNextWindowPos(.{ .x = 0, .y = 0 });
        zgui.setNextWindowSize(.{ .w = 300, .h = 400 });
        _ = zgui.begin("Lights", .{ .popen = &open });
        zgui.separatorText("Ambient Light");
        var ambientCol = [3]f32{ scene.ambientLight[0], scene.ambientLight[1], scene.ambientLight[2] };
        if (zgui.colorEdit3("Color", .{ .col = &ambientCol, .flags = zgui.ColorEditFlags{} })) {
            scene.ambientLight[0] = ambientCol[0];
            scene.ambientLight[1] = ambientCol[1];
            scene.ambientLight[2] = ambientCol[2];
        }
        var ambientLightIntensity = scene.ambientLight[3];
        if (zgui.inputFloat("Intensity", .{ .v = &ambientLightIntensity, .step = 0.1 })) {
            scene.ambientLight[3] = ambientLightIntensity;
        }

        const lights = &scene.lights;
        const numLights = lights.items.len;
        for (0..numLights) |i| {
            var light = &lights.items[i];

            var buf1: [32:0]u8 = undefined;
            const lightId = try std.fmt.bufPrintSentinel(&buf1, "Light-{d}", .{i}, 0);
            zgui.separatorText(lightId);

            var buf2: [32:0]u8 = undefined;
            const dirId = try std.fmt.bufPrintSentinel(&buf2, "Directional-{d}", .{i}, 0);
            var dirLight: bool = light.directional;
            _ = zgui.checkbox(dirId, .{ .v = &dirLight });
            if (light.directional) {
                var buf3: [32:0]u8 = undefined;
                const posId = try std.fmt.bufPrintSentinel(&buf3, "Angle-{d}", .{i}, 0);
                if (zgui.dragFloat(posId, .{ .v = &self.lightAngle, .speed = 0.50 })) {
                    if (self.lightAngle < 0) {
                        self.lightAngle = 0;
                    } else if (self.lightAngle > 180) {
                        self.lightAngle = 180;
                    }
                    light.pos[1] = -std.math.sin(std.math.degreesToRadians(self.lightAngle));
                    light.pos[2] = -std.math.cos(std.math.degreesToRadians(self.lightAngle));
                    light.pos = zm.normalize4(light.pos);
                }
            } else {
                var lightPos = [3]f32{ light.pos[0], light.pos[1], light.pos[2] };
                var buf3: [32:0]u8 = undefined;
                const posId = try std.fmt.bufPrintSentinel(&buf3, "Position-{d}", .{i}, 0);
                if (zgui.dragFloat3(posId, .{ .v = &lightPos, .speed = 0.05 })) {
                    light.pos[0] = lightPos[0];
                    light.pos[1] = lightPos[1];
                    light.pos[2] = lightPos[2];
                }
            }

            var lightCol = [3]f32{ light.color[0], light.color[1], light.color[2] };
            var buf4: [32:0]u8 = undefined;
            const lightColorId = try std.fmt.bufPrintSentinel(&buf4, "Color-{d}", .{i}, 0);

            if (zgui.colorEdit3(lightColorId, .{ .col = &lightCol, .flags = zgui.ColorEditFlags{} })) {
                light.color[0] = lightCol[0];
                light.color[1] = lightCol[1];
                light.color[2] = lightCol[2];
            }
        }
        zgui.end();
        zgui.endFrame();
        zgui.render();

        return zgui.io.getWantCaptureKeyboard() or zgui.io.getWantCaptureMouse();
    }

    pub fn input(self: *GameCtrl, engCtx: *eng.engine.EngCtx, deltaSec: f32) void {
        const guiHandled: bool = self.handleGui(engCtx) catch |err| {
            std.log.err("Error in handleGui: {any}", .{err});
            return;
        };
        if (guiHandled) {
            return;
        }

        if (self.playerCtrl) |*playerCtrl| {
            playerCtrl.input(engCtx, &self.gameCtx);
        }

        const inc: f32 = 10;
        var viewData = &engCtx.scene.camera.viewData;
        if (engCtx.wnd.isKeyPressed(sdl3.Scancode.w)) {
            viewData.moveForward(inc * deltaSec);
        } else if (engCtx.wnd.isKeyPressed(sdl3.Scancode.s)) {
            viewData.moveBack(inc * deltaSec);
        }
        if (engCtx.wnd.isKeyPressed(sdl3.Scancode.a)) {
            viewData.moveLeft(inc * deltaSec);
        } else if (engCtx.wnd.isKeyPressed(sdl3.Scancode.d)) {
            viewData.moveRight(inc * deltaSec);
        }
        if (engCtx.wnd.isKeyPressed(sdl3.Scancode.z)) {
            viewData.moveUp(inc * deltaSec);
        } else if (engCtx.wnd.isKeyPressed(sdl3.Scancode.x)) {
            viewData.moveDown(inc * deltaSec);
        }

        const mouseState = engCtx.wnd.mouseState;
        if (mouseState.flags.right) {
            const mouseInc: f32 = 0.1;
            viewData.addRotation(std.math.degreesToRadians(-mouseState.deltaY * mouseInc), std.math.degreesToRadians(-mouseState.deltaX * mouseInc));
        }
    }

    pub fn update(self: *GameCtrl, engCtx: *eng.engine.EngCtx, deltaSec: f32) void {
        if (self.playerCtrl) |*playerCtrl| {
            playerCtrl.update(deltaSec);
        }
        if (self.gameCtx.gameLevel) |*level| {
            level.updateBoxes(deltaSec);
        }
        self.animCtrl.update(engCtx);
    }
};
