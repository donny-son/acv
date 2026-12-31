#pragma once
#include <Security/Security.h>
#include <os/log.h>

#ifndef ACV_TEAM_ID
#define ACV_TEAM_ID "HD35YQ72U4"
#endif

// Called on the configuration/producer path, never in Core Audio's read callback.
// Do not cache trust by PID. PIDs are reused and a missing client ID is ambiguous.
static inline bool ACVIsProducer(pid_t pid) {
    if (pid <= 0) {
        os_log_error(OS_LOG_DEFAULT, "ACV: no media client process ID");
        return false;
    }
    CFNumberRef number = CFNumberCreate(NULL, kCFNumberIntType, &pid);
    if (!number) return false;
    const void *keys[] = { kSecGuestAttributePid, kSecGuestAttributeDynamicCode };
    const void *values[] = { number, kCFBooleanTrue };
    CFDictionaryRef query = CFDictionaryCreate(NULL, keys, values, 2,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFRelease(number);
    if (!query) return false;
    SecCodeRef code = NULL;
    OSStatus status = SecCodeCopyGuestWithAttributes(NULL, query, kSecCSDefaultFlags, &code);
    CFRelease(query);
    if (status != errSecSuccess || !code) {
        os_log_error(OS_LOG_DEFAULT, "ACV: producer lookup failed (%{public}d)", status);
        return false;
    }
    SecRequirementRef requirement = NULL;
    status = SecRequirementCreateWithString(CFSTR("anchor apple generic and identifier \"monitoros-helper\" and certificate leaf[subject.OU] = \"" ACV_TEAM_ID "\""),
                                          kSecCSDefaultFlags, &requirement);
    if (status == errSecSuccess && requirement)
        status = SecCodeCheckValidity(code, kSecCSDefaultFlags, requirement);
    bool allowed = status == errSecSuccess && requirement;
    if (!allowed) os_log_error(OS_LOG_DEFAULT, "ACV: producer signature rejected (%{public}d)", status);
    if (requirement) CFRelease(requirement);
    CFRelease(code);
    return allowed;
}
