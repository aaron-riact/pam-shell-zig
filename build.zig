const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // Create the shared library using the newer API
    const lib = b.addExecutable(.{
        .name = "pam_shell",
        .root_source_file = b.path("pam_shell.zig"),
        .target = target,
        .optimize = optimize,
    });
    
    // Convert to shared library
    lib.linkage = .dynamic;
    lib.kind = .lib;

    // Link against required libraries
    lib.linkLibC();
    lib.linkSystemLibrary("pam");

    // Install the library
    b.installArtifact(lib);
}
