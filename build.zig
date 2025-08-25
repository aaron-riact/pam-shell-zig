const std = @import("std");

pub fn build(b: *std.Build) void {
    const optimize = b.standardOptimizeOption(.{});

    // Create the shared library - try different approaches for 0.15.1
    const lib = if (@hasDecl(@TypeOf(b.*), "addSharedLibrary")) 
        // Method 1: Try addSharedLibrary if it exists
        b.addSharedLibrary(.{
            .name = "pam_shell",
            .root_source_file = b.path("pam_shell.zig"),
            .optimize = optimize,
        })
    else if (@hasDecl(@TypeOf(b.*), "addStaticLibrary"))
        // Method 2: Try addStaticLibrary and make it dynamic
        blk: {
            const static_lib = b.addStaticLibrary(.{
                .name = "pam_shell", 
                .root_source_file = b.path("pam_shell.zig"),
                .optimize = optimize,
            });
            static_lib.linkage = .dynamic;
            break :blk static_lib;
        }
    else 
        // Method 3: Use addExecutable as library
        blk: {
            const exe_lib = b.addExecutable(.{
                .name = "pam_shell",
                .root_source_file = b.path("pam_shell.zig"), 
                .optimize = optimize,
            });
            exe_lib.linkage = .dynamic;
            break :blk exe_lib;
        };

    // Link libraries
    lib.linkLibC();
    lib.linkSystemLibrary("pam");

    // Install artifact
    b.installArtifact(lib);
}
