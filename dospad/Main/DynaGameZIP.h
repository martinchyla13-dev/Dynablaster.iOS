// SPDX-License-Identifier: GPL-2.0-or-later
#import <Foundation/Foundation.h>
#include <zlib.h>

static uint16_t ZIP16(const uint8_t *p) { return p[0] | (uint16_t)p[1] << 8; }
static uint32_t ZIP32(const uint8_t *p) { return ZIP16(p) | (uint32_t)ZIP16(p + 2) << 16; }

static NSData *DynaZIPMember(const uint8_t *source, uint32_t packed, uint32_t size, unsigned method)
{
    if (method == 0) return packed == size ? [NSData dataWithBytes:source length:size] : nil;
    if (method != 8) return nil;
    NSMutableData *data = [NSMutableData dataWithLength:MAX(1u, size)];
    z_stream stream = {0};
    stream.next_in = (Bytef *)source;
    stream.avail_in = packed;
    stream.next_out = data.mutableBytes;
    stream.avail_out = (uInt)data.length;
    if (inflateInit2(&stream, -MAX_WBITS) != Z_OK) return nil;
    int status = inflate(&stream, Z_FINISH);
    inflateEnd(&stream);
    if (status != Z_STREAM_END || stream.total_out != size || stream.total_in != packed) return nil;
    data.length = size;
    return data;
}

static NSURL *DynaExtractGameZIP(NSURL *archive, NSURL *staging)
{
    const NSUInteger maximum = 256u * 1024u * 1024u;
    NSData *data = [NSData dataWithContentsOfURL:archive options:NSDataReadingMappedIfSafe error:nil];
    NSUInteger length = data.length;
    if (length < 22 || length > maximum) return nil;
    const uint8_t *bytes = data.bytes;
    NSUInteger end = length-22;
    const NSUInteger earliest = end > 65535 ? end-65535 : 0;
    while (ZIP32(bytes+end) != 0x06054b50 || end+22+ZIP16(bytes+end+20) != length) {
        if (end == earliest) return nil;
        --end;
    }
    uint16_t entries = ZIP16(bytes+end+10);
    uint32_t centralSize = ZIP32(bytes+end+12), offset = ZIP32(bytes+end+16);
    if (ZIP32(bytes+end+4) || ZIP16(bytes+end+8) != entries ||
        entries > 4096 || offset > end || centralSize > end-offset) return nil;

    NSFileManager *manager = NSFileManager.defaultManager;
    if (![manager createDirectoryAtURL:staging withIntermediateDirectories:YES attributes:nil error:nil]) return nil;
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    NSMutableArray<NSURL *> *candidates = [NSMutableArray array];
    NSUInteger total = 0, cursor = offset, limit = (NSUInteger)offset+centralSize;
    for (unsigned entry = 0; entry < entries; ++entry) {
        if (cursor + 46 > limit || ZIP32(bytes+cursor) != 0x02014b50) return nil;
        const uint8_t *header = bytes+cursor;
        unsigned flags = ZIP16(header+8), method = ZIP16(header+10);
        unsigned filename = ZIP16(header+28), extra = ZIP16(header+30), comment = ZIP16(header+32);
        uint32_t packed = ZIP32(header+20), size = ZIP32(header+24), local = ZIP32(header+42);
        unsigned kind = (ZIP32(header+38) >> 16) & 0170000;
        cursor += 46 + filename + extra + comment;
        if (cursor > limit || !filename || filename > 1024 || (flags & 1) || ZIP16(header+34) ||
            (kind && kind != 0040000 && kind != 0100000) ||
            size > maximum-total || local > offset || offset-local < 30 ||
            ZIP32(bytes+local) != 0x04034b50) return nil;
        total += size;
        NSString *path = [[NSString alloc] initWithBytes:header+46 length:filename encoding:NSUTF8StringEncoding];
        if (!path || [path rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound ||
            [path containsString:@"\\"] || [path containsString:@":"] || [path hasPrefix:@"/"]) return nil;
        BOOL directory = [path hasSuffix:@"/"] || kind == 0040000;
        if ([path hasSuffix:@"/"]) path = [path substringToIndex:path.length-1];
        NSArray<NSString *> *parts = [path componentsSeparatedByString:@"/"];
        if (parts.count > 32) return nil;
        NSURL *target = staging;
        for (NSString *part in parts) {
            if (!part.length || [part isEqualToString:@"."] || [part isEqualToString:@".."]) return nil;
            target = [target URLByAppendingPathComponent:part];
        }
        if ([parts.firstObject isEqualToString:@"__MACOSX"] || [parts.lastObject isEqualToString:@".DS_Store"])
            continue;
        NSString *normalized = path.precomposedStringWithCanonicalMapping.lowercaseString;
        if ([seen containsObject:normalized]) return nil;
        [seen addObject:normalized];
        NSURL *parent = directory ? target : target.URLByDeletingLastPathComponent;
        if (![manager createDirectoryAtURL:parent withIntermediateDirectories:YES attributes:nil error:nil]) return nil;
        if (directory) continue;

        NSUInteger payload = (NSUInteger)local + 30 + ZIP16(bytes+local+26) + ZIP16(bytes+local+28);
        if (payload > offset || packed > offset-payload) return nil;
        NSData *member = DynaZIPMember(bytes+payload, packed, size, method);
        if (!member || crc32(0, member.bytes, (uInt)member.length) != ZIP32(header+16) ||
            ![member writeToURL:target options:NSDataWritingWithoutOverwriting error:nil]) return nil;
        if ([parts.lastObject caseInsensitiveCompare:@"DYNA.EXE"] == NSOrderedSame)
            [candidates addObject:parent];
    }
    for (NSURL *candidate in candidates)
        if ([candidate.path isEqualToString:staging.path]) return candidate;
    return candidates.count == 1 ? candidates.firstObject : nil;
}
