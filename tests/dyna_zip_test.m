#import "../dospad/Main/DynaGameZIP.h"
#include <assert.h>
#include <stdio.h>

int main(int argc, const char **argv)
{
    @autoreleasepool {
        assert(argc == 2);
        NSURL *base = [NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[1]] isDirectory:YES];
        NSURL *valid = DynaExtractGameZIP([base URLByAppendingPathComponent:@"valid.zip"],
                                        [base URLByAppendingPathComponent:@"valid" isDirectory:YES]);
        assert([valid.lastPathComponent isEqualToString:@"Game"]);
        NSData *bytes = [NSData dataWithContentsOfURL:[valid URLByAppendingPathComponent:@"DYNA.EXE"]];
        assert([bytes isEqual:[@"fixture" dataUsingEncoding:NSUTF8StringEncoding]]);
        for (NSString *name in @[@"traversal", @"ambiguous", @"symlink", @"bad-crc"]) {
            NSURL *archive = [base URLByAppendingPathComponent:[name stringByAppendingPathExtension:@"zip"]];
            assert(!DynaExtractGameZIP(archive, [base URLByAppendingPathComponent:name isDirectory:YES]));
        }
        assert(![NSFileManager.defaultManager fileExistsAtPath:[base URLByAppendingPathComponent:@"escape"].path]);
    }
    puts("Nested ZIP import, traversal, symlink, ambiguous DOS root and CRC checks passed.");
}
