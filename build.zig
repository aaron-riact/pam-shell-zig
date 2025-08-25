const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // Create the shared library
    const lib = b.addSharedLibrary(.{
        .name = "pam_shell",
        .root_source_file = b.path("pam_shell.zig"),
        .target = target,
        .optimize = optimize,
    });

    // Link against required libraries
    lib.linkLibC();
    lib.linkSystemLibrary("pam");

    // Optional: Add compile-time options
    const single_threaded = b.option(bool, "single-threaded", "Build single-threaded version") orelse false;
    const no_stack_check = b.option(bool, "no-stack-check", "Disable stack overflow protection") orelse false;
    
    if (single_threaded) {
        lib.single_threaded = true;
    }
    
    if (no_stack_check) {
        lib.stack_check = false;
    }

    // Install the library
    b.installArtifact(lib);

    // Create installation step for PAM modules directory
    const install_pam = b.addInstallArtifact(lib, .{
        .dest_dir = .{ .override = .{ .custom = "../lib/security" } },
    });
    
    const install_pam_step = b.step("install-pam", "Install to PAM modules directory");
    install_pam_step.dependOn(&install_pam.step);

    // Create a step for building just the library
    const lib_step = b.step("lib", "Build the PAM module library");
    lib_step.dependOn(&lib.step);

    // Default step builds the library
    b.default_step = lib_step;
}
