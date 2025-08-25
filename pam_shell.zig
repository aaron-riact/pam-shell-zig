const std = @import("std");
const c = @cImport({
    @cDefine("PAM_SM_AUTH", {});
    @cDefine("PAM_SM_ACCOUNT", {});
    @cDefine("PAM_SM_SESSION", {});
    @cDefine("PAM_SM_PASSWORD", {});
    @cInclude("security/pam_modules.h");
    @cInclude("security/pam_ext.h");
    @cInclude("security/pam_appl.h");
    // Only include what we actually need
    @cInclude("stdio.h");
    @cInclude("stdlib.h");
    @cInclude("string.h");
    @cInclude("unistd.h");
    @cInclude("sys/wait.h");
    @cInclude("errno.h");
    @cInclude("syslog.h");
    @cInclude("signal.h");
});

const MODULE_NAME = "pam_shell";
const MAX_SCRIPT_PATH = 1024;
const MAX_BUFFER_SIZE = 4096;

// Structure to hold module arguments
const PamShellConfig = struct {
    script_path: [MAX_SCRIPT_PATH]u8 = [_]u8{0} ** MAX_SCRIPT_PATH,
    debug: bool = false,
    use_first_pass: bool = false,
    try_first_pass: bool = false,
};

// Convert shell exit codes to PAM return codes
fn exitCodeToPam(exit_code: i32) i32 {
    return switch (exit_code) {
        0 => c.PAM_SUCCESS,
        1 => c.PAM_AUTH_ERR,
        2 => c.PAM_ACCT_EXPIRED,
        3 => c.PAM_USER_UNKNOWN,
        4 => c.PAM_PERM_DENIED,
        5 => c.PAM_IGNORE,
        6 => c.PAM_AUTHINFO_UNAVAIL,
        7 => c.PAM_CRED_INSUFFICIENT,
        8 => c.PAM_CRED_ERR,
        9 => c.PAM_CRED_EXPIRED,
        10 => c.PAM_CRED_UNAVAIL,
        11 => c.PAM_MAXTRIES,
        12 => c.PAM_NEW_AUTHTOK_REQD,
        13 => c.PAM_SESSION_ERR,
        14 => c.PAM_SYSTEM_ERR,
        15 => c.PAM_SERVICE_ERR,
        else => c.PAM_SYSTEM_ERR,
    };
}

// Parse module arguments
fn parseArgs(pamh: ?*c.pam_handle_t, argc: i32, argv: [*c]const [*c]const u8, config: *PamShellConfig) i32 {
    // Initialize defaults
    config.* = PamShellConfig{};
    
    var i: i32 = 0;
    while (i < argc) : (i += 1) {
        const arg = std.mem.span(argv[@intCast(i)]);
        
        if (std.mem.startsWith(u8, arg, "script=")) {
            const script_path = arg[7..];
            const copy_len = @min(script_path.len, MAX_SCRIPT_PATH - 1);
            @memcpy(config.script_path[0..copy_len], script_path[0..copy_len]);
            config.script_path[copy_len] = 0;
        } else if (std.mem.eql(u8, arg, "debug")) {
            config.debug = true;
        } else if (std.mem.eql(u8, arg, "use_first_pass")) {
            config.use_first_pass = true;
        } else if (std.mem.eql(u8, arg, "try_first_pass")) {
            config.try_first_pass = true;
        } else {
            _ = c.pam_syslog(pamh, c.LOG_WARNING, "Unknown argument: %s", argv[@intCast(i)]);
        }
    }
    
    if (config.script_path[0] == 0) {
        _ = c.pam_syslog(pamh, c.LOG_ERR, "No script path specified");
        return c.PAM_SERVICE_ERR;
    }
    
    return c.PAM_SUCCESS;
}

// Execute script and handle communication
fn executeScript(
    pamh: ?*c.pam_handle_t, 
    script_path: [*c]const u8, 
    pam_function: [*c]const u8, 
    user: ?[*c]const u8,
    service: ?[*c]const u8, 
    config: *PamShellConfig
) i32 {
    var pipe_to_script: [2]i32 = undefined;
    var pipe_from_script: [2]i32 = undefined;
    var status: i32 = undefined;
    var ret: i32 = c.PAM_SUCCESS;
    
    // Create pipes
    if (c.pipe(&pipe_to_script) == -1 or c.pipe(&pipe_from_script) == -1) {
        _ = c.pam_syslog(pamh, c.LOG_ERR, "Failed to create pipes: %s", c.strerror(c.__errno_location().*));
        return c.PAM_SYSTEM_ERR;
    }
    
    // Fork and execute script
    const pid = c.fork();
    if (pid == -1) {
        _ = c.pam_syslog(pamh, c.LOG_ERR, "Failed to fork: %s", c.strerror(c.__errno_location().*));
        _ = c.close(pipe_to_script[0]);
        _ = c.close(pipe_to_script[1]);
        _ = c.close(pipe_from_script[0]);
        _ = c.close(pipe_from_script[1]);
        return c.PAM_SYSTEM_ERR;
    }
    
    if (pid == 0) {
        // Child process - execute script
        _ = c.close(pipe_to_script[1]);
        _ = c.close(pipe_from_script[0]);
        
        // Redirect stdin and stdout
        _ = c.dup2(pipe_to_script[0], c.STDIN_FILENO);
        _ = c.dup2(pipe_from_script[1], c.STDOUT_FILENO);
        
        _ = c.close(pipe_to_script[0]);
        _ = c.close(pipe_from_script[1]);
        
        // Set environment variables
        _ = c.setenv("PAM_FUNCTION", pam_function, 1);
        _ = c.setenv("PAM_USER", user orelse @as([*c]const u8, ""), 1);
        _ = c.setenv("PAM_SERVICE", service orelse @as([*c]const u8, ""), 1);
        
        // Execute script
        _ = c.execl("/bin/sh", "sh", script_path, @as(?*anyopaque, null));
        c.exit(127); // Should not reach here
    }
    
    // Parent process
    _ = c.close(pipe_to_script[0]);
    _ = c.close(pipe_from_script[1]);
    
    const script_stdin = c.fdopen(pipe_to_script[1], "w");
    const script_stdout = c.fdopen(pipe_from_script[0], "r");
    
    if (script_stdin == null or script_stdout == null) {
        _ = c.pam_syslog(pamh, c.LOG_ERR, "Failed to create file streams");
        if (script_stdin != null) _ = c.fclose(script_stdin);
        if (script_stdout != null) _ = c.fclose(script_stdout);
        _ = c.kill(pid, c.SIGTERM);
        _ = c.waitpid(pid, &status, 0);
        return c.PAM_SYSTEM_ERR;
    }
    
    // Send initial data to script
    _ = c.fprintf(script_stdin, "FUNCTION=%s\n", pam_function);
    _ = c.fprintf(script_stdin, "USER=%s\n", user orelse @as([*c]const u8, ""));
    _ = c.fprintf(script_stdin, "SERVICE=%s\n", service orelse @as([*c]const u8, ""));
    
    // Get password if needed for auth
    if (std.mem.eql(u8, std.mem.span(pam_function), "auth")) {
        if (config.use_first_pass or config.try_first_pass) {
            var password: ?*const anyopaque = null;
            _ = c.pam_get_item(pamh, c.PAM_AUTHTOK, &password);
            
            if (password != null) {
                _ = c.fprintf(script_stdin, "PASSWORD=%s\n", @as([*c]const u8, @ptrCast(password)));
            }
        }
    }
    
    _ = c.fprintf(script_stdin, "END_INIT\n");
    _ = c.fflush(script_stdin);
    
    // Communication loop - handle prompts and messages from script
    var buffer: [MAX_BUFFER_SIZE]u8 = undefined;
    while (c.fgets(&buffer, MAX_BUFFER_SIZE, script_stdout) != null) {
        // Remove newline
        const line = std.mem.span(@as([*:0]u8, @ptrCast(&buffer)));
        if (std.mem.endsWith(u8, line, "\n")) {
            buffer[line.len - 1] = 0;
        }
        
        if (config.debug) {
            _ = c.pam_syslog(pamh, c.LOG_DEBUG, "Script output: %s", &buffer);
        }
        
        if (std.mem.startsWith(u8, line, "PROMPT:")) {
            // Script wants to prompt user
            const prompt = line[7..];
            var msg = c.pam_message{
                .msg_style = c.PAM_PROMPT_ECHO_OFF, // Assume password prompt
                .msg = @ptrCast(prompt.ptr),
            };
            
            // Check if it's not a password prompt
            if (std.mem.indexOf(u8, prompt, "assword") == null and 
                std.mem.indexOf(u8, prompt, "Password") == null) {
                msg.msg_style = c.PAM_PROMPT_ECHO_ON;
            }
            
            const msgp = &msg;
            var resp: ?*c.pam_response = null;
            var conv: ?*c.pam_conv = null;
            
            // Get conversation function
            const conv_ret = c.pam_get_item(pamh, c.PAM_CONV, @ptrCast(&conv));
            if (conv_ret != c.PAM_SUCCESS or conv == null) {
                _ = c.pam_syslog(pamh, c.LOG_ERR, "Failed to get conversation function");
                _ = c.fprintf(script_stdin, "ERROR: No conversation function\n");
                _ = c.fflush(script_stdin);
                continue;
            }
            
            // Get user input
            const input_ret = conv.?.conv.?(1, @ptrCast(@constCast(&msgp)), &resp, conv.?.appdata_ptr);
            if (input_ret == c.PAM_SUCCESS and resp != null and resp.?.resp != null) {
                _ = c.fprintf(script_stdin, "%s\n", resp.?.resp);
                
                // Clear and free response
                const resp_len = std.mem.len(resp.?.resp);
                @memset(resp.?.resp[0..resp_len], 0);
                c.free(resp.?.resp);
                c.free(resp);
            } else {
                _ = c.fprintf(script_stdin, "\n");
            }
            _ = c.fflush(script_stdin);
            
        } else if (std.mem.startsWith(u8, line, "MESSAGE:")) {
            // Script wants to display a message
            const message = line[8..];
            var msg = c.pam_message{
                .msg_style = c.PAM_TEXT_INFO,
                .msg = @ptrCast(message.ptr),
            };
            
            const msgp = &msg;
            var resp: ?*c.pam_response = null;
            var conv: ?*c.pam_conv = null;
            
            const conv_ret = c.pam_get_item(pamh, c.PAM_CONV, @ptrCast(&conv));
            if (conv_ret == c.PAM_SUCCESS and conv != null) {
                _ = conv.?.conv.?(1, @ptrCast(@constCast(&msgp)), &resp, conv.?.appdata_ptr);
                if (resp != null) {
                    if (resp.?.resp != null) c.free(resp.?.resp);
                    c.free(resp);
                }
            }
            
        } else if (std.mem.startsWith(u8, line, "ERROR:")) {
            _ = c.pam_syslog(pamh, c.LOG_ERR, "Script error: %s", line[6..].ptr);
        } else if (std.mem.startsWith(u8, line, "LOG:")) {
            _ = c.pam_syslog(pamh, c.LOG_INFO, "Script log: %s", line[4..].ptr);
        }
        // Note: We no longer process SUCCESS/FAILURE/etc strings - we use exit codes
    }
    
    // Close streams and wait for script
    _ = c.fclose(script_stdin);
    _ = c.fclose(script_stdout);
    
    _ = c.waitpid(pid, &status, 0);
    
    // Convert script exit code to PAM return code
    if (c.WIFEXITED(status)) {
        const exit_code = c.WEXITSTATUS(status);
        ret = exitCodeToPam(exit_code);
        
        if (config.debug) {
            _ = c.pam_syslog(pamh, c.LOG_DEBUG, "Script exited with code %d (PAM code %d)", 
                           exit_code, ret);
        }
        
        // Special handling for script not found
        if (exit_code == 127) {
            _ = c.pam_syslog(pamh, c.LOG_ERR, "Script not found or not executable: %s", script_path);
            ret = c.PAM_SYSTEM_ERR;
        }
    } else if (c.WIFSIGNALED(status)) {
        const sig = c.WTERMSIG(status);
        _ = c.pam_syslog(pamh, c.LOG_ERR, "Script killed by signal %d", sig);
        ret = c.PAM_SYSTEM_ERR;
    } else {
        _ = c.pam_syslog(pamh, c.LOG_ERR, "Script terminated abnormally");
        ret = c.PAM_SYSTEM_ERR;
    }
    
    return ret;
}

// PAM authentication function
export fn pam_sm_authenticate(pamh: ?*c.pam_handle_t, flags: i32, argc: i32, argv: [*c]const [*c]const u8) i32 {
    _ = flags;
    var config = PamShellConfig{};
    var user: [*c]const u8 = undefined;
    var service: ?*const anyopaque = null;
    
    const ret = parseArgs(pamh, argc, argv, &config);
    if (ret != c.PAM_SUCCESS) {
        return ret;
    }
    
    // Get user and service
    _ = c.pam_get_user(pamh, &user, null);
    _ = c.pam_get_item(pamh, c.PAM_SERVICE, &service);
    
    if (config.debug) {
        const service_str = if (service != null) @as([*c]const u8, @ptrCast(service)) else @as([*c]const u8, "(unknown)");
        _ = c.pam_syslog(pamh, c.LOG_DEBUG, "Authenticating user %s for service %s", 
                       user, service_str);
    }
    
    return executeScript(pamh, &config.script_path, "auth", user, 
                        if (service != null) @as([*c]const u8, @ptrCast(service)) else null, &config);
}

// PAM account management function
export fn pam_sm_acct_mgmt(pamh: ?*c.pam_handle_t, flags: i32, argc: i32, argv: [*c]const [*c]const u8) i32 {
    _ = flags;
    var config = PamShellConfig{};
    var user: [*c]const u8 = undefined;
    var service: ?*const anyopaque = null;
    
    const ret = parseArgs(pamh, argc, argv, &config);
    if (ret != c.PAM_SUCCESS) {
        return ret;
    }
    
    _ = c.pam_get_user(pamh, &user, null);
    _ = c.pam_get_item(pamh, c.PAM_SERVICE, &service);
    
    return executeScript(pamh, &config.script_path, "account", user, 
                        if (service != null) @as([*c]const u8, @ptrCast(service)) else null, &config);
}

// PAM session management functions
export fn pam_sm_open_session(pamh: ?*c.pam_handle_t, flags: i32, argc: i32, argv: [*c]const [*c]const u8) i32 {
    _ = flags;
    var config = PamShellConfig{};
    var user: [*c]const u8 = undefined;
    var service: ?*const anyopaque = null;
    
    const ret = parseArgs(pamh, argc, argv, &config);
    if (ret != c.PAM_SUCCESS) {
        return ret;
    }
    
    _ = c.pam_get_user(pamh, &user, null);
    _ = c.pam_get_item(pamh, c.PAM_SERVICE, &service);
    
    return executeScript(pamh, &config.script_path, "session_open", user, 
                        if (service != null) @as([*c]const u8, @ptrCast(service)) else null, &config);
}

export fn pam_sm_close_session(pamh: ?*c.pam_handle_t, flags: i32, argc: i32, argv: [*c]const [*c]const u8) i32 {
    _ = flags;
    var config = PamShellConfig{};
    var user: [*c]const u8 = undefined;
    var service: ?*const anyopaque = null;
    
    const ret = parseArgs(pamh, argc, argv, &config);
    if (ret != c.PAM_SUCCESS) {
        return ret;
    }
    
    _ = c.pam_get_user(pamh, &user, null);
    _ = c.pam_get_item(pamh, c.PAM_SERVICE, &service);
    
    return executeScript(pamh, &config.script_path, "session_close", user, 
                        if (service != null) @as([*c]const u8, @ptrCast(service)) else null, &config);
}

// PAM credential setting function
export fn pam_sm_setcred(pamh: ?*c.pam_handle_t, flags: i32, argc: i32, argv: [*c]const [*c]const u8) i32 {
    var config = PamShellConfig{};
    var user: [*c]const u8 = undefined;
    var service: ?*const anyopaque = null;
    
    // Parse arguments
    const ret = parseArgs(pamh, argc, argv, &config);
    if (ret != c.PAM_SUCCESS) {
        return ret;
    }
    
    // Get user and service
    _ = c.pam_get_user(pamh, &user, null);
    _ = c.pam_get_item(pamh, c.PAM_SERVICE, &service);
    
    if (config.debug) {
        _ = c.pam_syslog(pamh, c.LOG_DEBUG, "Setting credentials for user %s, flags=%d", 
                       user orelse @as([*c]const u8, "(unknown)"), flags);
    }
    
    // Determine the credential operation
    const cred_function: [*c]const u8 = if (flags & c.PAM_ESTABLISH_CRED != 0)
        "cred_establish"
    else if (flags & c.PAM_DELETE_CRED != 0)
        "cred_delete"
    else if (flags & c.PAM_REINITIALIZE_CRED != 0)
        "cred_reinit"
    else if (flags & c.PAM_REFRESH_CRED != 0)
        "cred_refresh"
    else
        "cred_establish"; // Default
    
    return executeScript(pamh, &config.script_path, cred_function, user, 
                        if (service != null) @as([*c]const u8, @ptrCast(service)) else null, &config);
}

// PAM password changing function
export fn pam_sm_chauthtok(pamh: ?*c.pam_handle_t, flags: i32, argc: i32, argv: [*c]const [*c]const u8) i32 {
    var config = PamShellConfig{};
    var user: [*c]const u8 = undefined;
    var service: ?*const anyopaque = null;
    
    const ret = parseArgs(pamh, argc, argv, &config);
    if (ret != c.PAM_SUCCESS) {
        return ret;
    }
    
    _ = c.pam_get_user(pamh, &user, null);
    _ = c.pam_get_item(pamh, c.PAM_SERVICE, &service);
    
    const pass_function: [*c]const u8 = if (flags & c.PAM_PRELIM_CHECK != 0)
        "password_prelim"
    else if (flags & c.PAM_UPDATE_AUTHTOK != 0)
        "password_update"
    else
        "password";
    
    return executeScript(pamh, &config.script_path, pass_function, user, 
                        if (service != null) @as([*c]const u8, @ptrCast(service)) else null, &config);
}
