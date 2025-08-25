const std = @import("std");

pub fn build(b: *std.Build) void {
    const optimize = b.standardOptimizeOption(.{});

    // Try to create shared library using various 0.15.1 APIs
    if (@hasDecl(@TypeOf(b.*), "addSharedLibrary")) {
        // Method 1: addSharedLibrary (preferred)
        const lib = b.addSharedLibrary(.{
            .name = "pam_shell",
            .root_source_file = b.path("pam_shell.zig"),
            .optimize = optimize,
        });
        lib.linkLibC();
        lib.linkSystemLibrary("pam");
        b.installArtifact(lib);
    } else {
        // Fallback: Use system command
        const optimize_str = switch (optimize) {
            .Debug => "",
            .ReleaseSafe => "ReleaseSafe",
            .ReleaseFast => "ReleaseFast", 
            .ReleaseSmall => "ReleaseSmall",
        };
        
        const build_args = if (optimize_str.len > 0) 
            &[_][]const u8{ "zig", "build-lib", "pam_shell.zig", "-dynamic", "-lc", "-lpam", "-O", optimize_str }
        else 
            &[_][]const u8{ "zig", "build-lib", "pam_shell.zig", "-dynamic", "-lc", "-lpam" };
            
        const build_cmd = b.addSystemCommand(build_args);
        b.default_step.dependOn(&build_cmd.step);
    }
}
