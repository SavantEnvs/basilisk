// Writes the fuzz bytes to a scratch file under $TMPDIR (fallback /tmp) for loaders that take a path.
#pragma once
#include <cstdint>
#include <cstdlib>
#include <string>
#include <unistd.h>

struct ScratchFile
{
    std::string path;
    bool ok = false;
    ScratchFile(const uint8_t* data, size_t size, const char* suffix = "")
    {
        const char* dir = getenv("TMPDIR");
        std::string tmpl = std::string(dir && *dir ? dir : "/tmp") + "/bskfuzzXXXXXX" + suffix;
        std::string buf = tmpl;
        int fd = mkstemps(&buf[0], (int)std::string(suffix).size());
        if (fd < 0)
            return;
        size_t off = 0;
        while (off < size) {
            ssize_t w = write(fd, data + off, size - off);
            if (w <= 0)
                break;
            off += (size_t)w;
        }
        close(fd);
        path = buf;
        ok = off == size;
    }
    ~ScratchFile()
    {
        if (!path.empty())
            unlink(path.c_str());
    }
};
