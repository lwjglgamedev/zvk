# Chapter 10 - Vulkan Memory Allocator

This will be a short chapter where we will introduce the VMA library which will help us with Vulkan memory allocation.

You can find the complete source code for this chapter [here](../../booksamples/chapter-10).

## Vulkan Memory Allocator (VMA)

[Vulkan Memory Allocator (VMA)](https://github.com/GPUOpen-LibrariesAndSDKs/VulkanMemoryAllocator) is a library that will help us to
allocate memory in Vulkan in an easier and more efficient way. The advantages that this library provides, as stated in the GitHub page,
are:

- Reduction of boilerplate code.
- Separation of elements that should be managed together (memory and buffers).
- Memory type selection is complex and needs to be adapted to different GPUs.
- Allocation of large chunks of memory is much more efficient than allocating small chunks individually.

IMHO, the biggest advantages are the last ones. VMA helps you in selecting the most appropriate type of memory and hides the complexity of
managing large buffers to accommodate individual allocations while preventing fragmentation. In addition to that, VMA does not prevent you
from still managing allocations in the pure Vulkan way in case you need it.


## Setting dependencies

In order to use the VMA library you will need to add the following entry to the `build.zig.zon` file:

**File: build.zig.zon**
```
.{
    ...
    .dependencies = .{
        ...
        .vma = .{
            .url = "https://github.com/GPUOpen-LibrariesAndSDKs/VulkanMemoryAllocator/archive/refs/tags/v3.5.0.tar.gz",
            .hash = "N-V-__8AAIwTQQCo2Vn2vnA6AyuuVuy1gDUXA4Hld0ROVTJe",
        },
        ...
    }
    ...
}
```

We will also need to add the `translate-c` package by executing: `zig fetch --save git+https://codeberg.org/ziglang/translate-c#zig-0.17.x`.

We will need to add the VMA dependency in the `build.zig` file:

**File: build.zig**
```zig
pub fn build(b: *std.Build) void {
    ...
    // Vulkan
    const vkHeaders = b.dependency("vulkan_headers", .{});
    const vkIncludePath = vkHeaders.path("include");
    ...
    // VMA
    const vmaDep = b.dependency("vma", .{});
    const vmaIncludePath = vmaDep.path("include");
    exe.root_module.link_libcpp = true;

    // VMA C bindings via translate-c
    const vmaTranslateC = b.addTranslateC(.{
        .root_source_file = vmaDep.path("include/vk_mem_alloc.h"),
        .target = target,
        .optimize = optimize,
    });
    vmaTranslateC.addIncludePath(vmaIncludePath);
    vmaTranslateC.addIncludePath(vkIncludePath);
    const vmaC = vmaTranslateC.createModule();
    ...
    vk.addImport("vma_c", vmaC);
    ...
    vk.addIncludePath(vmaIncludePath);
    vk.addIncludePath(vkIncludePath);
    vk.addCSourceFile(.{ .file = b.path("src/eng/vk/vma.cpp"), .flags = &.{"-std=c++17"} });
    ...
}
```

You will see we add the usual dependency but we need to:
- Specify that the `include` directory in the VMA dependency shall be added to the path where Zig looks for C headers.
- Add Vulkan headers to the `vk` module so it can be accessed by VMA.
- Add a source file to properly link the symbols defined by the VMA header. This file needs to be created manually and is defined like this:

**File: src/eng/vk/vma.cpp**
```c
#define VMA_IMPLEMENTATION
#define VMA_STATIC_VULKAN_FUNCTIONS 0
#define VMA_DYNAMIC_VULKAN_FUNCTIONS 1
#include <vk_mem_alloc.h>
```

In this file we state that Vulkan symbols shall be linked dynamically and we include the `vk_mem_alloc.h` header file that includes VMA
code.

## Memory allocator

We will create a new struct named `VkVmaAlloc` to handle the initialization of the VMA library. This struct will be defined in a new file:
`src/eng/vk/vma.zig` (Remember to include it in the `mod.zig` file: `pub const vma = @import("vma.zig");`). It is defined like this:

**File: src/eng/vk/vma.zig**
```zig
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
```

The `create` function instantiates a VMA allocator by setting up a `VmaAllocatorCreateInfo` structure. In this structure we set up the
device and physical device handles and a `VmaVulkanFunctions` structure which provides references to the Vulkan functions that this library
will use. It is very important to properly set the `vulkanApiVersion` to `vulkan.API_VERSION_1_3` (`VK_API_VERSION_1_3`). If you forget to
use this, since we are using Vulkan 1.3, you will find strange issues when allocating buffers.

In the file we define some convenience `enum`s to prevent the rest of the code from having to access VMA.

We will create an instance of the `VkVmaAlloc` in the `VkCtx` struct:

**File: src/eng/vk/vkCtx.zig**
```zig
pub const VkCtx = struct {
    ...
    vkVmaAlloc: vk.vma.VkVmaAlloc,
    ...
    pub fn create(allocator: std.mem.Allocator, constants: com.common.Constants, window: sdl3.video.Window) !VkCtx {
        ...
        const vkVmaAlloc = try vk.vma.VkVmaAlloc.create(vkInstance, vkPhysDevice, vkDevice);
        ...
        return .{
            ...
            .vkVmaAlloc = vkVmaAlloc,
            ...
        }
    }

    pub fn cleanup(self: *VkCtx, allocator: std.mem.Allocator) void {
        ...
        self.vkVmaAlloc.cleanup();
        ...
    }
    ...
};
```

The next step is to modify the `VkBuffer` struct to use the VMA library. We will start with the attributes:

**File: src/eng/vk/vkBuffer.zig**
```zig
const vma = vk.vma.vma;

pub const VkBuffer = struct {
    size: u64,
    buffer: vulkan.Buffer,
    allocation: vma.VmaAllocation,
    mappedData: ?*anyopaque,
    ...
};
```

The `allocation` attribute is a handle to the allocated memory, which will be used later on to refer to that block and to perform the map
and unmap operations. This removes the need to have the memory handle. Let's review the changes in the `create` function:

**File: src/eng/vk/vkBuffer.zig**
```zig
pub const VkBuffer = struct {
    ...
    pub fn create(
        vkCtx: *const vk.ctx.VkCtx,
        size: u64,
        bufferUsage: vulkan.BufferUsageFlags,
        vmaFlags: u32,
        vmaUsage: vk.vma.VmaUsage,
        vmaReqFlags: vk.vma.VmaMemoryFlags,
    ) !VkBuffer {
        const createInfo = vulkan.BufferCreateInfo{
            .size = size,
            .usage = bufferUsage,
            .sharing_mode = vulkan.SharingMode.exclusive,
        };

        const allocInfo = vma.VmaAllocationCreateInfo{
            .flags = vmaFlags,
            .usage = @intFromEnum(vmaUsage),
            .requiredFlags = @intFromEnum(vmaReqFlags),
        };

        var buffer: vulkan.Buffer = undefined;
        var allocation: vma.VmaAllocation = undefined;
        var allocation_info: vma.VmaAllocationInfo = undefined;
        if (vma.vmaCreateBuffer(
            vkCtx.vkVmaAlloc.vmaAlloc,
            @ptrCast(&createInfo),
            &allocInfo,
            @ptrCast(&buffer),
            &allocation,
            &allocation_info,
        ) != 0) {
            return error.BufferCreationFailed;
        }
        return .{
            .size = size,
            .buffer = buffer,
            .allocation = allocation,
            .mappedData = allocation_info.pMappedData,
        };
    }
    ...
};
```

The `create` function now receives four parameters that control how the buffer and its memory are created:

- `bufferUsage`: The Vulkan buffer usage flags (for example, `transfer_src` or `vertex_buffer`). It is used in the `VkBufferCreateInfo`
structure, which is otherwise the same as before.
- `vmaFlags`: The VMA allocation flags (`VMA_ALLOCATION_CREATE_X`), such as `VMA_ALLOCATION_CREATE_HOST_ACCESS_SEQUENTIAL_WRITE_BIT`
for buffers that the CPU writes to.
- `vmaUsage`: The intended memory usage, which tells VMA how the buffer will be used. The recommended approach is to always set it to 
`VMA_MEMORY_USAGE_AUTO` and let VMA manage it for us.
- `vmaReqFlags`: The Vulkan memory property flags that the allocated memory must have, such as
`VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT` or `VK_MEMORY_PROPERTY_HOST_COHERENT_BIT`.

After that, we call the `vmaCreateBuffer` function which creates the Vulkan buffer, allocates the memory for it and binds the buffer to the
allocated memory. The rest of the functions of the `VkBuffer` struct that also need to be modified are shown below:

**File: src/eng/vk/vkBuffer.zig**
```zig
pub const VkBuffer = struct {
    ...
    pub fn cleanup(self: *const VkBuffer, vkCtx: *const vk.ctx.VkCtx) void {
        const c_buffer: vma.VkBuffer = @ptrFromInt(@intFromEnum(self.buffer));
        vma.vmaDestroyBuffer(vkCtx.vkVmaAlloc.vmaAlloc, c_buffer, self.allocation);
    }

    pub fn flush(self: *const VkBuffer, vkCtx: *const vk.ctx.VkCtx) void {
        _ = vma.vmaFlushAllocation(vkCtx.vkVmaAlloc.vmaAlloc, self.allocation, 0, self.size);
    }

    pub fn map(self: *const VkBuffer, vkCtx: *const vk.ctx.VkCtx) !?*anyopaque {
        var mappedPtr: ?*anyopaque = null;
        if (vma.vmaMapMemory(vkCtx.vkVmaAlloc.vmaAlloc, self.allocation, &mappedPtr) != 0) {
            return error.MemoryMapFailed;
        }
        return mappedPtr orelse error.NullPointerReturned;
    }

    pub fn unMap(self: *const VkBuffer, vkCtx: *const vk.ctx.VkCtx) void {
        vma.vmaUnmapMemory(vkCtx.vkVmaAlloc.vmaAlloc, self.allocation);
    }
};
```

We need to modify the way the buffer resources are freed. Since the buffer and the associated memory are created in a single call, we can
now free them by just calling the `vmaDestroyBuffer` function. Map and unmap operations also need to call VMA functions: `vmaMapMemory` for
mapping the memory and `vmaUnmapMemory` for unmapping. We have added a new method to flush the contents of CPU mapped buffers if we do not
want to use the coherent flag to do it automatically for us.


The code inside the `src/eng/vk/vkImage.zig` file needs substantial changes, since the allocation mechanisms for images and the associated
memory change a lot when using VMA. We first need to define memory usage flags in the `VkImageData` struct:

**File: src/eng/vk/vkImage.zig**
```zig
...
const vma = vk.vma.vma;

pub const VkImageData = struct {
    ...
    memUsage: u32 = vma.VMA_ALLOCATION_CREATE_DEDICATED_MEMORY_BIT,
    ...
};
```

The `VkImage` attributes also need to be modified. We will no longer need to keep track of the allocated memory, but we will need to keep an
allocation handle, as in the case of the `VkBuffer` struct.

**File: src/eng/vk/vkImage.zig**
```zig
pub const VkImage = struct {
    image: vma.VkImage,
    allocation: vma.VmaAllocation,
    ...
};
```

The `create` function now looks like this:

**File: src/eng/vk/vkImage.zig**
```zig
pub const VkImage = struct {
    ...
    pub fn create(vkCtx: *const vk.ctx.VkCtx, vkImageData: VkImageData) !VkImage {
        const createInfo = vma.VkImageCreateInfo{
            .sType = vma.VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO,
            .imageType = vma.VK_IMAGE_TYPE_2D,
            .format = @as(c_uint, @intCast(@intFromEnum(vkImageData.format))),
            .extent = .{
                .width = vkImageData.width,
                .height = vkImageData.height,
                .depth = 1,
            },
            .mipLevels = vkImageData.mipLevels,
            .arrayLayers = vkImageData.arrayLayers,
            .samples = @as(c_uint, @intCast(vkImageData.sampleCount.toInt())),
            .initialLayout = vma.VK_IMAGE_LAYOUT_UNDEFINED,
            .sharingMode = vma.VK_SHARING_MODE_EXCLUSIVE,
            .usage = @as(c_uint, @intCast(vkImageData.usage.toInt())),
        };

        const allocCreateInfo = vma.VmaAllocationCreateInfo{
            .usage = vma.VMA_MEMORY_USAGE_AUTO,
            .flags = vkImageData.memUsage,
            .priority = 1.0,
        };

        var image: vma.VkImage = undefined;
        var allocation: vma.VmaAllocation = undefined;
        if (vma.vmaCreateImage(
            vkCtx.vkVmaAlloc.vmaAlloc,
            @ptrCast(&createInfo),
            @ptrCast(&allocCreateInfo),
            @ptrCast(&image),
            &allocation,
            null,
        ) != 0) {
            return error.ImageCreationFailed;
        }
        return .{
            .image = image,
            .allocation = allocation,
            .width = vkImageData.width,
            .height = vkImageData.height,
        };
    }
    ...
};
```

We now use a `VmaAllocationCreateInfo` structure with a `VMA_MEMORY_USAGE_AUTO` usage value and the memory usage flags. The `vmaCreateImage`
function will take care of allocating and binding the memory.

We also need to update the `cleanup` function to use `vmaDestroyImage`:

**File: src/eng/vk/vkImage.zig**
```zig
pub const VkImage = struct {
    ...
    pub fn cleanup(self: *const VkImage, vkCtx: *const vk.ctx.VkCtx) void {
        vma.vmaDestroyImage(vkCtx.vkVmaAlloc.vmaAlloc, self.image, self.allocation);
    }
    ...
};
```

The next struct to be modified is the `VkTexture` one. This struct uses a buffer to store the texture image contents. Since the `VkBuffer`
`create` function has been modified, we need to update the code to correctly specify the usage flags.

**File: src/eng/vk/vkTexture.zig**
```zig
pub const VkTexture = struct {
    ...
    pub fn create(vkCtx: *const vk.ctx.VkCtx, vkTextureInfo: *const VkTextureInfo) !VkTexture {
        ...
        const image: vulkan.Image = @fromBackingInt(@intCast(@intFromPtr(vkImage.image)));
        var vkImageView = try vk.imv.VkImageView.create(vkCtx.vkDevice, image, imageViewData);
        errdefer vkImageView.cleanup(vkCtx.vkDevice);
        ...
        const vkStageBuffer = try vk.buf.VkBuffer.create(
            vkCtx,
            dataSize,
            vulkan.BufferUsageFlags{ .transfer_src = true },
            @backingInt(vk.vma.VmaFlags.VmaAllocationCreateHostAccessSequentialWriteBit),
            vk.vma.VmaUsage.VmaUsageAuto,
            vk.vma.VmaMemoryFlags.MemoryPropertyHostVisibleBitAndCoherent,
        );
        errdefer vkStageBuffer.cleanup(vkCtx);
        ...
    }
    ...
};
```

In this case, since it is a buffer that needs to be accessed by both CPU and GPU, we use the
`VmaAllocationCreateHostAccessSequentialWriteBit` (`VMA_ALLOCATION_CREATE_HOST_ACCESS_SEQUENTIAL_WRITE_BIT`) and the
`MemoryPropertyHostVisibleBitAndCoherent` (`VK_MEMORY_PROPERTY_HOST_COHERENT_BIT`) flags. In addition to that, we need to cast the
`VkImage` `image` handle so it can be used by the image view.

This cast needs to be applied whenever we use the image:

**File: src/eng/vk/vkTexture.zig**
```zig
pub const VkTexture = struct {
    ...
    fn recordMipMap(self: *const VkTexture, vkCtx: *const vk.ctx.VkCtx, cmdHandle: vulkan.CommandBuffer) void {
        ...
        const image: vulkan.Image = @fromBackingInt(@intCast(@intFromPtr(self.vkImage.image)));
        ...
        var barrier = [_]vulkan.ImageMemoryBarrier2{.{
            ...
            .image = image,
        }};
        ...
        for (1..self.mipLevels) |i| {
            ...
            device.cmdBlitImage(
                cmdHandle,
                image,
                vulkan.ImageLayout.transfer_src_optimal,
                image,
                vulkan.ImageLayout.transfer_dst_optimal,
                &imageBlit,
                vulkan.Filter.linear,
            );
            ...
        }
        ...
        const endBarriers = [_]vulkan.ImageMemoryBarrier2{.{
            ...
            .image = image,
        }};
    }

    pub fn recordTransition(self: *VkTexture, vkCtx: *const vk.ctx.VkCtx, cmdHandle: vulkan.CommandBuffer) void {
        ...
        const image: vulkan.Image = @fromBackingInt(@intCast(@intFromPtr(self.vkImage.image)));
        const initBarriers = [_]vulkan.ImageMemoryBarrier2{.{
            ...
            .image = image,
        }};
        ...
        device.cmdCopyBufferToImage(
            cmdHandle,
            self.vkStageBuffer.?.buffer,
            image,
            vulkan.ImageLayout.transfer_dst_optimal,
            &region,
        );
        ...
    }
};
```

The `ModelsCache` struct also needs to be updated with small changes due to the changes in `VkBuffer`:

**File: src/eng/modelsCache.zig**
```zig
pub const ModelsCache = struct {
    ...
    pub fn init(
        self: *ModelsCache,
        allocator: std.mem.Allocator,
        io: std.Io,
        vkCtx: *const vk.ctx.VkCtx,
        cmdPool: *vk.cmd.VkCmdPool,
        vkQueue: vk.queue.VkQueue,
        initData: *const eng.engine.InitData,
    ) !void {
        ...
        for (initData.models) |*modelData| {
            ...
            for (modelData.meshes.items) |meshData| {
                ...
                const srcVtxBuffer = try vk.buf.VkBuffer.create(
                    vkCtx,
                    verticesSize,
                    vulkan.BufferUsageFlags{ .transfer_src = true },
                    @backingInt(vk.vma.VmaFlags.VmaAllocationCreateHostAccessSequentialWriteBit),
                    vk.vma.VmaUsage.VmaUsageAuto,
                    vk.vma.VmaMemoryFlags.MemoryPropertyHostVisibleBitAndCoherent,
                );
                var vtxAppended = false;
                errdefer if (!vtxAppended) srcVtxBuffer.cleanup(vkCtx);
                try srcBuffers.append(allocator, srcVtxBuffer);
                vtxAppended = true;
                const dstVtxBuffer = try vk.buf.VkBuffer.create(
                    vkCtx,
                    verticesSize,
                    vulkan.BufferUsageFlags{ .vertex_buffer = true, .transfer_dst = true },
                    @backingInt(vk.vma.VmaFlags.None),
                    vk.vma.VmaUsage.VmaUsageAuto,
                    vk.vma.VmaMemoryFlags.None,
                );
                ...
                const srcIdxBuffer = try vk.buf.VkBuffer.create(
                    vkCtx,
                    indicesSize,
                    vulkan.BufferUsageFlags{ .transfer_src = true },
                    @backingInt(vk.vma.VmaFlags.VmaAllocationCreateHostAccessSequentialWriteBit),
                    vk.vma.VmaUsage.VmaUsageAuto,
                    vk.vma.VmaMemoryFlags.MemoryPropertyHostVisibleBitAndCoherent,
                );
                var idxAppended = false;
                errdefer if (!idxAppended) srcIdxBuffer.cleanup(vkCtx);
                try srcBuffers.append(allocator, srcIdxBuffer);
                idxAppended = true;
                const dstIdxBuffer = try vk.buf.VkBuffer.create(
                    vkCtx,
                    indicesSize,
                    vulkan.BufferUsageFlags{ .index_buffer = true, .transfer_dst = true },
                    @backingInt(vk.vma.VmaFlags.None),
                    vk.vma.VmaUsage.VmaUsageAuto,
                    vk.vma.VmaMemoryFlags.None,
                );
                ...
            }
            ...
        }
        ...
    }
    ...
};
```

We also need to update the `MaterialsCache` struct:

**File: src/eng/modelsCache.zig**
```zig
pub const MaterialsCache = struct {
    ...
    pub fn init(
        self: *MaterialsCache,
        allocator: std.mem.Allocator,
        io: std.Io,
        vkCtx: *const vk.ctx.VkCtx,
        textureCache: *eng.tcach.TextureCache,
        cmdPool: *vk.cmd.VkCmdPool,
        vkQueue: vk.queue.VkQueue,
        initData: *const eng.engine.InitData,
    ) !void {
        ...
        const srcBuffer = try vk.buf.VkBuffer.create(
            vkCtx,
            buffSize,
            vulkan.BufferUsageFlags{ .transfer_src = true },
            @backingInt(vk.vma.VmaFlags.VmaAllocationCreateHostAccessSequentialWriteBit),
            vk.vma.VmaUsage.VmaUsageAuto,
            vk.vma.VmaMemoryFlags.MemoryPropertyHostVisibleBitAndCoherent,
        );
        defer srcBuffer.cleanup(vkCtx);
        const dstBuffer = try vk.buf.VkBuffer.create(
            vkCtx,
            buffSize,
            vulkan.BufferUsageFlags{ .storage_buffer = true, .transfer_dst = true },
            @backingInt(vk.vma.VmaFlags.None),
            vk.vma.VmaUsage.VmaUsageAuto,
            vk.vma.VmaMemoryFlags.None,
        );
        errdefer dstBuffer.cleanup(vkCtx);
        ...
    }
    ...
};
```

We also need to update the `src/eng/vk/vkUtils.zig` file to modify `createHostVisibleBuff`:

**File: src/eng/vk/vkUtils.zig**
```zig
...
pub fn createHostVisibleBuff(
    allocator: std.mem.Allocator,
    vkCtx: *vk.ctx.VkCtx,
    id: []const u8,
    size: u64,
    bufferUsage: vulkan.BufferUsageFlags,
    vkDescSetLayout: vk.desc.VkDescSetLayout,
) !vk.buf.VkBuffer {
    const buffer = try vk.buf.VkBuffer.create(
        vkCtx,
        size,
        bufferUsage,
        @intFromEnum(vk.vma.VmaFlags.VmaAllocationCreateHostAccessSequentialWriteBit),
        vk.vma.VmaUsage.VmaUsageAuto,
        vk.vma.VmaMemoryFlags.MemoryPropertyHostVisibleBitAndCoherent,
    );
    errdefer buffer.cleanup(vkCtx);

    const descSet = try vkCtx.vkDescAllocator.addDescSet(
        allocator,
        vkCtx.vkPhysDevice,
        vkCtx.vkDevice,
        id,
        vkDescSetLayout,
    );
    const layoutInfo = vkDescSetLayout.layoutInfos[0];
    descSet.setBuffer(vkCtx.vkDevice, buffer, layoutInfo.binding, layoutInfo.descType);

    return buffer;
}
```

We also need to update the `RenderScn` struct to accommodate the way we handle image handles now:

**File: src/eng/renderScn.zig**
```zig
pub const RenderScn = struct {
    ...
    pub fn render(
        self: *RenderScn,
        vkCtx: *const vk.ctx.VkCtx,
        engCtx: *const eng.engine.EngCtx,
        vkCmd: vk.cmd.VkCmdBuff,
        modelsCache: *const eng.mcach.ModelsCache,
        materialsCache: *const eng.mcach.MaterialsCache,
        imageIndex: u32,
        frameIdx: u8,
    ) !void {
        ...
        const image: vulkan.Image = @fromBackingInt(@intCast(@intFromPtr(self.depthAttachments[imageIndex].vkImage.image)));
        const initBarriers = [_]vulkan.ImageMemoryBarrier2{.{
            ...
            .image = image,
        }};
        ...
    }
    ...
};
```

Finally, we update the `Attachment` struct to properly handle image handles.

**File: src/eng/render.zig**
```zig
pub const Attachment = struct {
    ...
    pub fn create(vkCtx: *const vk.ctx.VkCtx, width: u32, height: u32, format: vulkan.Format, usage: vulkan.ImageUsageFlags) !Attachment {
        ...
        const image: vulkan.Image = @fromBackingInt(@intCast(@intFromPtr(vkImage.image)));
        var vkImageView = try vk.imv.VkImageView.create(vkCtx.vkDevice, image, imageViewData);
        errdefer vkImageView.cleanup(vkCtx.vkDevice);
        ...
    }
    ...
};
```

[Back to Table of Contents](../README.md)

[Previous chapter](../chapter-09/chapter-09.md) | [Next chapter](../chapter-11/chapter-11.md)