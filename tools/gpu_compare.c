/* Hardware counters of the whole GPU, with any driver. Built and run by
 * gpu_compare.sh.   gpu_compare <samples> <ms each>  > file */
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

#define RW(n, s) _IOC(_IOC_READ | _IOC_WRITE, 0x80, n, s)
#define W(n, s)  _IOC(_IOC_WRITE, 0x80, n, s)

struct hdr { uint16_t type, version; uint8_t pad[4]; };
struct item { struct hdr h; uint8_t block, set, pad[2]; uint16_t instances, values; uint64_t mask[2]; };
struct request { struct hdr h; uint8_t block_or_mode, set, pad[6]; uint64_t mask[2]; };
struct meta {
   struct hdr h;
   union {
      struct { uint64_t start_ns, end_ns, seq, user; uint32_t flags, pad; } sample;
      struct { uint32_t n, pad; uint64_t cycles[4]; } clock;
      struct { uint8_t block, idx, set, pad8; uint32_t state, offset, pad32; } block;
   };
};
struct cmd { uint16_t cmd, pad[3]; uint64_t user; };
struct got { uint64_t seq, offset; };
_Static_assert(sizeof(struct item) == 32 && sizeof(struct request) == 32 &&
               sizeof(struct meta) == 48, "kernel layout");

static int fail(const char *what)
{
   fprintf(stderr, "%s: %s\n", what, strerror(errno));
   return 1;
}

int main(int argc, char **argv)
{
   const int n = argc > 1 ? atoi(argv[1]) : 30, ms = argc > 2 ? atoi(argv[2]) : 1000;
   static const char letters[] = "FTMS"; /* front end, tiler, memory, shader core */
   static struct item items[64];
   static struct request req[16];
   static uint64_t v[4][128];
   unsigned nr[4] = {0}, r = 0;

   int fd = open("/dev/mali0", O_RDWR | O_CLOEXEC);
   if (fd < 0)
      return fail("/dev/mali0");
   struct { uint16_t major, minor; } ver = {1, 21};
   uint32_t flags = 0;
   if (ioctl(fd, RW(52, 4), &ver))
      return fail("version");
   if (ioctl(fd, W(1, 4), &flags))
      return fail("context");

   struct { uint32_t size, count; uint64_t list; } info = {0};
   if (ioctl(fd, RW(56, 16), &info))
      return fail("counters");
   if (info.size != sizeof(items[0]) || !info.count || info.count > 64) {
      fprintf(stderr, "counters: %u items of %u bytes\n", info.count, info.size);
      return 1;
   }
   info.list = (uintptr_t)items;
   if (ioctl(fd, RW(56, 16), &info))
      return fail("counter list");

   req[r++].h.type = 1 << 12; /* mode: manual */
   for (unsigned i = 0; i < info.count; i++) {
      const struct item *it = &items[i];
      if (it->h.type || !it->instances || it->block > 3 || nr[it->block])
         continue;
      nr[it->block] = it->values > 128 ? 128 : it->values;
      req[r].h.type = 1 << 12 | 1;
      req[r].block_or_mode = it->block;
      req[r].set = it->set;
      req[r].mask[0] = it->mask[0];
      req[r++].mask[1] = it->mask[1];
   }
   union {
      struct { uint32_t count, size; uint64_t req; } in;
      struct { uint32_t meta, map; } out;
   } setup = {.in = {r + 1, sizeof(req[0]), (uintptr_t)req}};
   const int c = ioctl(fd, RW(57, 16), &setup);
   if (c < 0)
      return fail("counter setup");
   const uint32_t msize = setup.out.meta, size = setup.out.map;
   const uint8_t *map = mmap(NULL, size, PROT_READ, MAP_SHARED, c, 0);
   if (map == MAP_FAILED || msize < sizeof(struct meta))
      return fail("counter memory");

   const unsigned long CMD = _IOC(_IOC_WRITE, 0xBF, 0, 16);
   const unsigned long GET = _IOC(_IOC_READ, 0xBF, 1, 16);
   const unsigned long PUT = _IOC(_IOC_WRITE, 0xBF, 0x10, 16);
   struct cmd cm = {.cmd = 1};
   if (ioctl(c, CMD, &cm))
      return fail("start");

   for (int i = 0; i <= n; i++) {
      struct got s = {0};
      double ns = 0;
      if (i)
         usleep(ms * 1000);
      cm.cmd = 3;
      if (ioctl(c, CMD, &cm) || ioctl(c, GET, &s))
         return fail("sample");
      memset(v, 0, sizeof(v));
      for (uint64_t at = s.offset; at + sizeof(struct meta) <= size; at += msize) {
         struct meta m;
         memcpy(&m, map + at, sizeof(m));
         if (!m.h.type)
            break;
         if (m.h.type == 2 << 12) {
            ns = (double)(m.sample.end_ns - m.sample.start_ns);
         } else if (m.h.type == (2 << 12 | 2) && m.block.block < 4) {
            const unsigned b = m.block.block;
            if (m.block.offset + nr[b] * 8ull > size)
               continue;
            for (unsigned k = 0; k < nr[b]; k++) {
               uint64_t x;
               memcpy(&x, map + m.block.offset + k * 8, 8);
               v[b][k] += x;
            }
         }
      }
      if (ioctl(c, PUT, &s))
         return fail("sample done");
      if (!i)
         continue; /* from the start to the first sample */
      printf("C ms=%.1f", ns / 1e6);
      for (unsigned b = 0; b < 4; b++)
         for (unsigned k = 4; k < nr[b]; k++)
            if (v[b][k])
               printf(" %c%u=%llu", letters[b], k, (unsigned long long)v[b][k]);
      printf("\n");
      fflush(stdout);
   }
   cm.cmd = 2;
   ioctl(c, CMD, &cm);
   return 0;
}
