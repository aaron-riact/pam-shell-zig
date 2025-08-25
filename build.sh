zig build-lib pam_shell.zig -dynamic -lc -lpam

# small build
zig build-lib pam_shell.zig -dynamic -lc -lpam -O ReleaseSmall

# very small
zig build-lib pam_shell.zig -dynamic -lc -lpam -O ReleaseSmall -fno-stack-check -fsingle-threaded


# others
#
# Basic optimized build
zig build -Doptimize=ReleaseSmall

# Build with custom options for minimal size
zig build -Doptimize=ReleaseSmall -Dsingle-threaded=true -Dno-stack-check=true

# Install directly to PAM directory (requires appropriate permissions)
sudo zig build install-pam -Doptimize=ReleaseSmall

# Cross-compile for different architecture
zig build -Dtarget=x86_64-linux -Doptimize=ReleaseSmall


# now we have a build file
zig build -Doptimize=ReleaseSmall
