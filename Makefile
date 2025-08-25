# PAM Shell Module Makefile

# Default target
all: pam_shell.so

# Build the shared library
pam_shell.so: pam_shell.zig
	zig build-lib pam_shell.zig -dynamic -lc -lpam -O ReleaseSmall
	mv libpam_shell.so pam_shell.so

# Build debug version
debug: pam_shell.zig
	zig build-lib pam_shell.zig -dynamic -lc -lpam
	mv libpam_shell.so pam_shell.so

# Build minimal size version
small: pam_shell.zig
	zig build-lib pam_shell.zig -dynamic -lc -lpam -O ReleaseSmall -fno-stack-check -fsingle-threaded
	mv libpam_shell.so pam_shell.so

# Install to system PAM directory
install: pam_shell.so
	sudo cp pam_shell.so /lib/x86_64-linux-gnu/security/
	sudo chmod 644 /lib/x86_64-linux-gnu/security/pam_shell.so

# Clean build artifacts
clean:
	rm -f *.so *.o
	rm -rf zig-cache/

# Show file size
size: pam_shell.so
	ls -lh pam_shell.so
	file pam_shell.so

.PHONY: all debug small install clean size
