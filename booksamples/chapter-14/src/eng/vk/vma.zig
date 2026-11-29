const std = @import("std");
const vulkan = @import("vulkan");
const vke = @import("mod.zig");
pub const vma = @import("vma_c");

pub const VmaFlags = enum(u32) {
    None = 0,
    VmaAllocationCreateHostAccessSequentialWriteBit = vma.VMA_ALLOCATION_CREATE_HOST_ACCESS_SEQUENTIAL_WRITE_BIT,
    CreateMappedBit = vma.VMA_ALLOCATION_CREATE_MAPPED_BIT,
};

pub const VmaUsage = enum(u32) {
    VmaUsageAuto = vma.VMA_MEMORY_USAGE_AUTO,
};

pub const VmaMemoryFlags = enum(u32) {
    None = 0,
    MemoryPropertyHostVisibleBitAndCoherent = vma.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | vma.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT,
};

pub const VkVmaAlloc = struct {
    vmaAlloc: vma.VmaAllocator,

    pub fn create(vkInstance: vke.inst.VkInstance, vkPhysDevice: vke.phys.VkPhysDevice, vkDevice: vke.dev.VkDevice) !VkVmaAlloc {
        var vulkanFuncs = std.mem.zeroes(vma.VmaVulkanFunctions);
        vulkanFuncs.vkGetInstanceProcAddr = @ptrCast(vkInstance.vkb.dispatch.vkGetInstanceProcAddr);
        vulkanFuncs.vkGetDeviceProcAddr = @ptrCast(vkInstance.instanceProxy.wrapper.dispatch.vkGetDeviceProcAddr);

        var createInfo = std.mem.zeroes(vma.VmaAllocatorCreateInfo);
        createInfo.physicalDevice = @ptrFromInt(@intFromPtr(vkPhysDevice.pdev));
        createInfo.device = @ptrFromInt(@intFromPtr(vkDevice.deviceProxy.handle));
        createInfo.instance = @ptrFromInt(@intFromPtr(vkInstance.instanceProxy.handle));
        createInfo.pVulkanFunctions = &vulkanFuncs;
        createInfo.vulkanApiVersion = @bitCast(vulkan.API_VERSION_1_3);

        var vmaAlloc: vma.VmaAllocator = undefined;
        if (vma.vmaCreateAllocator(&createInfo, &vmaAlloc) != 0) {
            return error.VmaAllocatorCreationFailed;
        }
        return .{ .vmaAlloc = vmaAlloc };
    }

    pub fn cleanup(self: *const VkVmaAlloc) void {
        vma.vmaDestroyAllocator(self.vmaAlloc);
    }
};
