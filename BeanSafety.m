/* Copyright (c) 2026 Gregory Casamento <greg.casamento@gmail.com>
   SPDX-License-Identifier: GPL-3.0-or-later */
#import "BeanSafety.h"
#include <errno.h>
#include <string.h>
#include <stdio.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/stat.h>
#ifdef __linux__
#include <sys/syscall.h>
#endif

static BOOL
WriteError(NSError **error, NSString *path, int code)
{
  if (error != NULL)
    *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:code
      userInfo:[NSDictionary dictionaryWithObjectsAndKeys:
        path, NSFilePathErrorKey,
        [NSString stringWithFormat:@"Could not save %@: %s", path,
          strerror(code)], NSLocalizedDescriptionKey, nil]];
  return NO;
}

/* Check every child: GNUstep's directory wrapper writer ignores failures. */
static BOOL
WriteTree(NSFileWrapper *wrapper, NSString *path, NSError **error)
{
  NSFileManager *manager = [NSFileManager defaultManager];
  if ([wrapper isRegularFile])
    {
      int descriptor = open([path fileSystemRepresentation],
        O_WRONLY | O_CREAT | O_EXCL, 0600);
      if (descriptor < 0) return WriteError(error, path, errno);
      NSData *data = [wrapper regularFileContents];
      const unsigned char *bytes = [data bytes];
      NSUInteger remaining = [data length];
      while (remaining > 0)
        {
          ssize_t count = write(descriptor, bytes, remaining);
          if (count < 0 && errno == EINTR) continue;
          if (count <= 0)
            {
              int code = count == 0 ? EIO : errno;
              close(descriptor);
              return WriteError(error, path, code);
            }
          remaining -= count;
          bytes += count;
        }
      if (fsync(descriptor) != 0)
        {
          int code = errno;
          close(descriptor);
          return WriteError(error, path, code);
        }
      if (close(descriptor) != 0) return WriteError(error, path, errno);
      return YES;
    }
  if (![wrapper isDirectory])
    return WriteError(error, path, EINVAL);
  if (![manager createDirectoryAtPath:path withIntermediateDirectories:NO
      attributes:[NSDictionary dictionaryWithObject:
        [NSNumber numberWithInt:0700] forKey:NSFilePosixPermissions]
      error:error])
    return NO;
  NSDictionary *children = [wrapper fileWrappers];
  NSEnumerator *names = [children keyEnumerator];
  NSString *name;
  while ((name = [names nextObject]))
    {
      if ([name length] == 0 || ![name isEqual:[name lastPathComponent]]
          || [name isEqual:@".."] || [name isEqual:@"."])
        return WriteError(error, path, EINVAL);
      if (!WriteTree([children objectForKey:name],
          [path stringByAppendingPathComponent:name], error))
        return NO;
    }
  return YES;
}

BOOL
BeanWriteWrapper(NSFileWrapper *wrapper, NSString *path, NSError **error)
{
  if (error != NULL)
    *error = nil;
  if (wrapper == nil || path == nil)
    return WriteError(error, path ? path : @"(no destination)", EINVAL);
  NSFileManager *manager = [NSFileManager defaultManager];
  NSString *parent = [path stringByDeletingLastPathComponent];
  NSString *stage = [parent stringByAppendingPathComponent:
    [@".Bean-save-" stringByAppendingString:
      [[NSProcessInfo processInfo] globallyUniqueString]]];
  struct stat original;
  BOOL exists = lstat([path fileSystemRepresentation], &original) == 0;
  /* Never replace a symlink or an unwritable original by accident. */
  if (exists && (S_ISLNK(original.st_mode)
      || access([path fileSystemRepresentation], W_OK) != 0))
    return WriteError(error, path, EACCES);
  if (!WriteTree(wrapper, stage, error))
    {
      [manager removeItemAtPath:stage error:NULL];
      return NO;
    }
  if (exists)
    chmod([stage fileSystemRepresentation], original.st_mode & 0777);
  int result;
  if (exists && [wrapper isDirectory])
    {
#ifdef __linux__
      /* Exchange complete packages in one atomic operation. The old package
         stays at stage until the exchange succeeds. */
      result = syscall(SYS_renameat2, AT_FDCWD,
        [stage fileSystemRepresentation], AT_FDCWD,
        [path fileSystemRepresentation], 2 /* RENAME_EXCHANGE */);
#else
      /* Fail safely when the platform cannot atomically replace a package. */
      errno = ENOTSUP;
      result = -1;
#endif
    }
  else
    result = rename([stage fileSystemRepresentation],
                    [path fileSystemRepresentation]);
  int savedErrno = errno;
  [manager removeItemAtPath:stage error:NULL];
  if (result != 0)
    return WriteError(error, path, savedErrno);
  return YES;
}

NSString *
BeanRecoveryDirectory(void)
{
  NSArray *paths = NSSearchPathForDirectoriesInDomains(
    NSApplicationSupportDirectory, NSUserDomainMask, YES);
  return [[paths objectAtIndex:0]
    stringByAppendingPathComponent:@"Bean/Recovery"];
}
