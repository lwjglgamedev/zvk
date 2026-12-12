const eng = @import("mod.zig");
const std = @import("std");
const zm = @import("zmath");

pub const EntityAnimation = struct {
    animationIdx: usize,
    currentFrame: usize,
    frameStartTs: ?std.Io.Timestamp,
    started: bool,
};

pub const Entity = struct {
    animation: ?EntityAnimation = null,
    id: []const u8,
    modelId: []const u8,
    pos: zm.F32x4,
    modelMatrix: zm.Mat,
    rotation: zm.Quat,
    scale: f32,

    pub fn create(allocator: std.mem.Allocator, id: []const u8, modelId: []const u8) !*Entity {
        const ownedId = try allocator.dupe(u8, id);
        errdefer allocator.free(ownedId);
        var entity = try allocator.create(Entity);
        errdefer allocator.destroy(entity);
        entity.id = ownedId;
        entity.modelId = try allocator.dupe(u8, modelId);
        entity.pos = zm.f32x4(0, 0, 0, 1);
        entity.modelMatrix = zm.identity();
        entity.rotation = zm.f32x4(0, 0, 0, 1);
        entity.scale = 1.0;

        entity.update();
        return entity;
    }

    pub fn cleanup(self: *Entity, allocator: std.mem.Allocator) void {
        allocator.free(self.id);
        allocator.free(self.modelId);
        allocator.destroy(self);
    }

    pub fn nextFrame(self: *Entity) void {
        if (self.animation) |*anim| {
            if (anim.started) {
                anim.currentFrame = (anim.currentFrame + 1) % anim.maxFrames;
            }
        }
    }

    pub fn resetRotation(self: *Entity) void {
        self.rotation = zm.f32x4(0.0, 0.0, 0.0, 1.0);
        self.update();
    }

    pub fn rotateY(self: *Entity, radians: f32) void {
        const rot = zm.quatFromAxisAngle(zm.f32x4(0.0, 1.0, 0.0, 0.0), radians);
        self.rotation = zm.qmul(self.rotation, rot);
        self.update();
    }

    pub fn setAnimation(self: *Entity, io: std.Io, animationIdx: usize, started: bool) void {
        const frameStartTs = if (started) std.Io.Clock.now(.awake, io) else null;
        self.animation = .{
            .animationIdx = animationIdx,
            .frameStartTs = frameStartTs,
            .currentFrame = 0,
            .started = started,
        };
    }

    pub fn setPos(self: *Entity, x: f32, y: f32, z: f32) void {
        self.pos[0] = x;
        self.pos[1] = y;
        self.pos[2] = z;
    }

    pub fn update(self: *Entity) void {
        const translation = zm.translation(self.pos[0], self.pos[1], self.pos[2]);
        const scaling = zm.scaling(self.scale, self.scale, self.scale);
        const rotation = zm.quatToMat(self.rotation);
        self.modelMatrix = zm.mul(zm.mul(scaling, rotation), translation);
    }
};
