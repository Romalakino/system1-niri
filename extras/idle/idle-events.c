/* Listen only for Wayland idle/resume events. No keyboard or pointer access. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wayland-client.h>
#include "idle.h"

static struct wl_seat *seat;
static struct ext_idle_notifier_v1 *notifier;

static void global(void *data, struct wl_registry *r, uint32_t id,
                   const char *name, uint32_t version) {
    if (!seat && !strcmp(name, "wl_seat"))
        seat = wl_registry_bind(r, id, &wl_seat_interface, 1);
    if (!notifier && !strcmp(name, "ext_idle_notifier_v1"))
        notifier = wl_registry_bind(r, id, &ext_idle_notifier_v1_interface,
                                    version >= 2 ? 2 : 1);
}
static void removed(void *data, struct wl_registry *r, uint32_t id) {}
static void idle(void *data, struct ext_idle_notification_v1 *n) { puts("idle"); }
static void active(void *data, struct ext_idle_notification_v1 *n) { puts("active"); }

int main(int argc, char **argv) {
    int seconds = argc == 2 ? atoi(argv[1]) : 0;
    if (seconds < 1 || seconds > 86400) return 2;
    struct wl_display *d = wl_display_connect(NULL);
    if (!d) return 1;
    struct wl_registry *r = wl_display_get_registry(d);
    const struct wl_registry_listener reg = {global, removed};
    wl_registry_add_listener(r, &reg, NULL);
    if (wl_display_roundtrip(d) < 0 || !seat || !notifier) return 1;
    struct ext_idle_notification_v1 *n = ext_idle_notifier_v1_get_version(notifier) >= 2
        ? ext_idle_notifier_v1_get_input_idle_notification(notifier, seconds * 1000, seat)
        : ext_idle_notifier_v1_get_idle_notification(notifier, seconds * 1000, seat);
    const struct ext_idle_notification_v1_listener events = {idle, active};
    setvbuf(stdout, NULL, _IOLBF, 0);
    ext_idle_notification_v1_add_listener(n, &events, NULL);
    while (wl_display_dispatch(d) >= 0) {}
    return 1;
}
