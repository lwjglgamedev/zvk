const eng = @import("eng");
const std = @import("std");

const log = std.log.scoped(.main);

pub const AnimCtrl = struct {
    allocator: std.mem.Allocator,
    animModelsMap: std.StringArrayHashMapUnmanaged([]const eng.mdata.AnimationData),

    pub fn addModel(self: *AnimCtrl, modelId: []const u8, animations: []const eng.mdata.AnimationData) !void {
        const owned = try self.allocator.dupe(eng.mdata.AnimationData, animations);
        errdefer self.allocator.free(owned);

        if (self.animModelsMap.getEntry(modelId)) |entry| {
            self.allocator.free(entry.value_ptr.*);
            entry.value_ptr.* = owned;
            return;
        }

        const key = try self.allocator.dupe(u8, modelId);
        errdefer self.allocator.free(key);
        try self.animModelsMap.put(self.allocator, key, owned);
    }

    pub fn cleanup(self: *AnimCtrl) void {
        var it = self.animModelsMap.iterator();
        while (it.next()) |entry| {
            self.allocator.free(entry.key_ptr.*);
            self.allocator.free(entry.value_ptr.*);
        }
        self.animModelsMap.deinit(self.allocator);
    }

    pub fn create(allocator: std.mem.Allocator) AnimCtrl {
        const animModelsMap: std.StringArrayHashMapUnmanaged([]const eng.mdata.AnimationData) = .empty;
        return .{
            .allocator = allocator,
            .animModelsMap = animModelsMap,
        };
    }

    pub fn update(self: *const AnimCtrl, engCtx: *eng.engine.EngCtx) void {
        const now = std.Io.Clock.now(.awake, engCtx.io);
        var iter = engCtx.scene.entitiesMap.valueIterator();
        while (iter.next()) |listRef| {
            for (listRef.items) |entity| {
                const entityAnim = if (entity.animation) |*a| a else continue;
                if (!entityAnim.started) {
                    continue;
                }
                const animModelDataArr = self.animModelsMap.get(entity.modelId) orelse continue;
                if (entityAnim.animationIdx >= animModelDataArr.len) {
                    log.warn("Trying to access animation idx[{d}] beyong animation model list [{d}] for model [{s}]", .{
                        entityAnim.animationIdx,
                        animModelDataArr.len,
                        entity.modelId,
                    });
                    continue;
                }
                const animModelData = animModelDataArr[entityAnim.animationIdx];
                const elapsedMillis: f32 = @floatFromInt(entityAnim.frameStartTs.?.durationTo(now).toMilliseconds());

                if (elapsedMillis < animModelData.frameMillis) continue;

                entityAnim.currentFrame = (entityAnim.currentFrame + 1) % animModelData.frames.len;
                entityAnim.frameStartTs = now;
            }
        }
    }
};
