const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // Try the newer API first, fallback if needed
    const lib = if (@hasDecl(@TypeOf(b.*), "addSharedLibrary"))
        b.addSharedLibrary(.{
            .name = "pam_shell",
            .root_source_file = b.path("pam_shell.zig"),
            .target = target,
            .optimize = optimize,
        })
    else blk: {
        const static_lib = b.addStaticLibrary(.{
            .name = "pam_shell",
            .root_source_file = b.path("pam_shell.zig"),
            .target = target,
            .optimize = optimize,
        });
        static_lib.linkage = .dynamic;
        break :blk static_lib;
    };

    // Link against required libraries
    lib.linkLibC();
    lib.linkSystemLibrary("pam");

    // Install the library
    b.installArtifact(lib);

    // Create a step for building just the library
    const lib_step = b.step("lib", "Build the PAM module library");
    lib_step.dependOn(&lib.step);

    // Default build
    b.getInstallStep().dependOn(&lib.step);
}
