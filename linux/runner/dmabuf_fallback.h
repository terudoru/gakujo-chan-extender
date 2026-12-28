#ifndef RUNNER_DMABUF_FALLBACK_H_
#define RUNNER_DMABUF_FALLBACK_H_

#include <glib.h>

// WebKit's DMA-BUF renderer can leave the page blank on virtio-gpu VMs and with
// NVIDIA's driver. Everywhere else, turning it off makes scrolling stutter.
inline bool needs_dmabuf_fallback(const char* drm_class = "/sys/class/drm") {
  g_autoptr(GDir) dir = g_dir_open(drm_class, 0, nullptr);
  if (dir == nullptr) {
    return false;
  }
  while (const gchar* name = g_dir_read_name(dir)) {
    g_autofree gchar* link =
        g_build_filename(drm_class, name, "device", "driver", nullptr);
    g_autofree gchar* target = g_file_read_link(link, nullptr);
    if (target == nullptr) {
      continue;
    }
    g_autofree gchar* driver = g_path_get_basename(target);
    // A virtio GPU's card may hang off the transport device instead.
    if (g_str_equal(driver, "virtio_gpu") || g_str_equal(driver, "virtio-pci") ||
        g_str_equal(driver, "virtio-mmio") || g_str_equal(driver, "nvidia")) {
      return true;
    }
  }
  return false;
}

#endif  // RUNNER_DMABUF_FALLBACK_H_
