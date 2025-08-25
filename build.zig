const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // Use addModule approach which should work in 0.15.x
    const lib = b.addModule("pam_shell", .{
        .root_source_file = b.path("pam_shell.zig"),
        .target = target,
        .optimize = optimize,
    });

    // Alternative: Create using system command
    const build_cmd = b.addSystemCommand(&[_][]const u8{
        "zig", "build-lib", "pam_shell.zig", 
        "-dynamic", "-lc", "-lpam", "-O", "ReleaseSmall"
    });
    
    const build_step = b.step("lib", "Build PAM shared library");
    build_step.dependOn(&build_cmd.step);
    
    b.default_step = build_step;
}
