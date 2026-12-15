//! All UI and Quartz callbacks run on the main run loop. No worker can
//! continue swallowing keys after the UI thread stops servicing the tap.
mod watchdog;
use std::{cell::RefCell, ffi::c_void, ptr::null_mut};
use watchdog::Watchdog;

type Handle = *mut c_void;
type Callback = extern "C" fn(Handle, u32, Handle, Handle) -> Handle;
unsafe extern "C" {
    fn run_menu(preview: bool);
    fn media_key(event: Handle) -> bool;
    fn monotonic_ms() -> u64;
    fn IsSecureEventInputEnabled() -> u8;
    fn AXIsProcessTrusted() -> bool;
    fn CGEventSourceButtonState(state: i32, button: u32) -> bool;
    fn CGEventSourceKeyState(state: i32, key: u16) -> bool;
    fn CGEventTapCreate(
        place: u32,
        order: u32,
        options: u32,
        mask: u64,
        cb: Callback,
        info: Handle,
    ) -> Handle;
    fn CGEventTapEnable(tap: Handle, enable: bool);
    fn CGEventTapIsEnabled(tap: Handle) -> bool;
    fn CGEventGetIntegerValueField(event: Handle, field: u32) -> i64;
    fn CFMachPortCreateRunLoopSource(allocator: Handle, port: Handle, order: isize) -> Handle;
    fn CFMachPortInvalidate(port: Handle);
    fn CFRunLoopGetMain() -> Handle;
    fn CFRunLoopAddSource(loop_: Handle, source: Handle, mode: Handle);
    fn CFRunLoopSourceInvalidate(source: Handle);
    fn CFRelease(value: Handle);
    static kCFRunLoopCommonModes: Handle;
}

const KEY_DOWN: u32 = 10;
const KEY_UP: u32 = 11;
const FLAGS: u32 = 12;
const SYSTEM: u32 = 14;
// Quartz left/right buttons, motion and drags, wheel, other buttons and drags.
// No cursor disassociation or hardware state to undo if the process exits.
const POINTER_MASK: u64 = 0b1111111 << 1 | 1 << 22 | 0b111 << 25;
const MASK: u64 = POINTER_MASK | (1 << KEY_DOWN) | (1 << KEY_UP) | (1 << FLAGS) | (1 << SYSTEM);
const ESCAPE: i64 = 53;

#[derive(Default)]
struct Timer {
    end: u64,
    first_escape: u64,
    count: u8,
}
impl Timer {
    fn start(now: u64, seconds: u32) -> Option<Self> {
        if !matches!(seconds, 60 | 180 | 300) {
            return None;
        }
        Some(Self {
            end: now.checked_add(u64::from(seconds) * 1000)?,
            ..Self::default()
        })
    }
    fn remaining(&self, now: u64) -> u32 {
        self.end.saturating_sub(now).div_ceil(1000) as u32
    }
    // Lazy checks keep non-keyboard data and disabled notifications opaque.
    fn block(
        &mut self,
        kind: u32,
        now: u64,
        unavailable: impl FnOnce() -> bool,
        escape: impl FnOnce() -> bool,
        media: impl FnOnce() -> bool,
    ) -> bool {
        // Timeout and user-disable notifications must never re-arm the tap.
        if kind >= u32::MAX - 1 || self.remaining(now) == 0 || unavailable() {
            self.end = 0;
            return false;
        }
        match kind {
            KEY_UP => {
                if escape() {
                    self.escape(now);
                }
                true
            }
            KEY_DOWN | FLAGS => true,
            SYSTEM => media(),
            _ => kind < 64 && POINTER_MASK & (1 << kind) != 0,
        }
    }
    fn escape(&mut self, now: u64) {
        if self.count == 0 || now.saturating_sub(self.first_escape) > 1500 {
            self.first_escape = now;
            self.count = 0;
        }
        self.count += 1;
        if self.count >= 3 {
            self.end = 0;
        }
    }
}

struct Session {
    tap: Handle,
    source: Handle,
    timer: Timer,
    watchdog: Watchdog,
}
impl Drop for Session {
    fn drop(&mut self) {
        // Both create functions transfer ownership. Invalidate before releasing.
        unsafe {
            CGEventTapEnable(self.tap, false);
            CFMachPortInvalidate(self.tap);
            if !self.source.is_null() {
                CFRunLoopSourceInvalidate(self.source);
                CFRelease(self.source);
            }
            CFRelease(self.tap);
        }
    }
}
thread_local! {static ACTIVE:RefCell<Option<Session>>=const {RefCell::new(None)};}

extern "C" fn filter(_: Handle, kind: u32, event: Handle, _: Handle) -> Handle {
    ACTIVE.with(|slot| {
        let Ok(mut guard) = slot.try_borrow_mut() else {
            return event;
        };
        let Some(s) = guard.as_mut() else {
            return event;
        };
        filter_event(
            &mut s.timer,
            kind,
            event,
            unsafe { monotonic_ms() },
            || unsafe { IsSecureEventInputEnabled() != 0 },
        )
    })
}

// The event is borrowed only for this call. No event data outlives it.
fn filter_event(
    timer: &mut Timer,
    kind: u32,
    event: Handle,
    now: u64,
    secure: impl FnOnce() -> bool,
) -> Handle {
    let block = timer.block(
        kind,
        now,
        || event.is_null() || secure(),
        || unsafe { CGEventGetIntegerValueField(event, 9) == ESCAPE },
        || unsafe { media_key(event) },
    );
    if block { null_mut() } else { event }
}

#[unsafe(no_mangle)]
extern "C" fn stop_cleaning() {
    let old = ACTIVE.with(|slot| slot.take());
    drop(old);
}

#[unsafe(no_mangle)]
extern "C" fn begin_cleaning(seconds: u32) -> i32 {
    if ACTIVE.with(|slot| slot.borrow().is_some()) {
        return -1;
    }
    unsafe {
        if !AXIsProcessTrusted() {
            return -2;
        }
        if IsSecureEventInputEnabled() != 0 {
            return -3;
        }
        if (0..128).any(|key| key != 57 && CGEventSourceKeyState(1, key))
            || (0..32).any(|button| CGEventSourceButtonState(1, button))
        {
            return -4;
        }
        let Some(timer) = Timer::start(monotonic_ms(), seconds) else {
            return -1;
        };
        let Ok(watchdog) = Watchdog::start() else {
            return -1;
        };
        // Session tap, head insertion, active filter. Never seize HID devices.
        let tap = CGEventTapCreate(1, 0, 0, MASK, filter, null_mut());
        if tap.is_null() {
            return -1;
        }
        let source = CFMachPortCreateRunLoopSource(null_mut(), tap, 0);
        let session = Session {
            tap,
            source,
            timer,
            watchdog,
        };
        if source.is_null() {
            return -1;
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
        CGEventTapEnable(tap, true);
        if !CGEventTapIsEnabled(tap) {
            return -1;
        }
        ACTIVE.with(|slot| slot.replace(Some(session)));
        0
    }
}

#[unsafe(no_mangle)]
extern "C" fn seconds_left() -> u32 {
    let left = ACTIVE.with(|slot| {
        let guard = slot.borrow();
        let Some(s) = guard.as_ref() else { return 0 };
        unsafe {
            if !s.watchdog.pulse()
                || !CGEventTapIsEnabled(s.tap)
                || IsSecureEventInputEnabled() != 0
                || !AXIsProcessTrusted()
            {
                return 0;
            }
            s.timer.remaining(monotonic_ms())
        }
    });
    if left == 0 {
        stop_cleaning();
    }
    left
}

fn main() {
    unsafe { run_menu(std::env::args_os().any(|a| a == "--preview")) }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn bounded() {
        for n in [0, 1, 30, 120, 240, 301, u32::MAX] {
            assert!(Timer::start(1, n).is_none());
        }
        assert!(Timer::start(u64::MAX, 60).is_none());
        for n in [60, 180, 300] {
            let timer = Timer::start(500, n).unwrap();
            assert_eq!(timer.remaining(500), n);
            assert_eq!(timer.remaining(timer.end - 1), 1);
            assert_eq!(timer.remaining(timer.end), 0);
            assert_eq!(timer.remaining(u64::MAX), 0);
        }
    }
    #[test]
    fn escape_window() {
        let mut t = Timer::start(0, 60).unwrap();
        for now in [50, 200, 1600, 1650] {
            t.escape(now);
        }
        assert!(t.remaining(1650) > 0);
        t.escape(1800);
        assert_eq!(t.remaining(1800), 0);
    }
    #[test]
    fn idle_passes_through() {
        let event = std::ptr::dangling_mut();
        for kind in [KEY_DOWN, KEY_UP, FLAGS, SYSTEM, 1, 5, 22, 27, u32::MAX] {
            assert_eq!(filter(null_mut(), kind, event, null_mut()), event);
        }
        stop_cleaning();
        assert_eq!(seconds_left(), 0);
    }

    #[test]
    fn tap_mask_matches_filtered_events() {
        let mut t = Timer::start(0, 60).unwrap();
        for kind in 0..64 {
            let expected = matches!(kind,1..=7|10..=12|14|22|25..=27);
            assert_eq!(MASK & (1 << kind) != 0, expected);
            assert_eq!(t.block(kind, 1, || false, || false, || true), expected);
        }
        assert!(!t.block(SYSTEM, 1, || false, || panic!(), || false));
    }
    #[test]
    fn pointer_returns_on_timeout_interrupt_or_escape() {
        for kind in [1, 2, 3, 4, 5, 6, 7, 22, 25, 26, 27] {
            let mut t = Timer::start(0, 300).unwrap();
            let pointer =
                |t: &mut Timer, now| t.block(kind, now, || false, || panic!(), || panic!());
            assert!(pointer(&mut t, 299999));
            assert!(!pointer(&mut t, 300000));
            let mut t = Timer::start(0, 180).unwrap();
            for now in 1..=3 {
                t.escape(now);
            }
            assert!(!pointer(&mut t, 4));
            let mut t = Timer::start(0, 60).unwrap();
            assert!(!t.block(u32::MAX, 1, || false, || false, || false));
            assert!(!pointer(&mut t, 2));
        }
    }
    #[test]
    fn native_mouse_events_are_filtered_without_posting() {
        #[repr(C)]
        struct Point {
            x: f64,
            y: f64,
        }
        unsafe extern "C" {
            fn CGEventCreateMouseEvent(
                source: Handle,
                kind: u32,
                point: Point,
                button: u32,
            ) -> Handle;
            fn CGEventGetType(event: Handle) -> u32;
        }
        for (kind, button) in [
            (1, 0),
            (2, 0),
            (3, 1),
            (4, 1),
            (5, 0),
            (6, 0),
            (7, 1),
            (25, 2),
            (26, 2),
            (27, 2),
        ] {
            let mut timer = Timer::start(0, 60).unwrap();
            let event = unsafe {
                CGEventCreateMouseEvent(null_mut(), kind, Point { x: 0., y: 0. }, button)
            };
            assert!(!event.is_null());
            assert_eq!(unsafe { CGEventGetType(event) }, kind);
            assert!(filter_event(&mut timer, kind, event, 1, || false).is_null());
            assert_eq!(
                filter_event(&mut timer, kind, event, 60000, || false),
                event
            );
            unsafe { CFRelease(event) };
        }
    }
    #[test]
    fn interruptions_fail_open_permanently() {
        for (kind, now, secure) in [
            (u32::MAX, 1, false),
            (u32::MAX - 1, 1, false),
            (KEY_UP, 60000, false),
            (KEY_UP, 1, true),
        ] {
            let mut t = Timer::start(0, 60).unwrap();
            assert!(!t.block(kind, now, || secure, || panic!(), || panic!()));
            assert!(!t.block(KEY_DOWN, now + 1, || panic!(), || panic!(), || panic!()));
        }
    }
    #[test]
    fn last_escape_is_swallowed_then_keys_pass() {
        let mut t = Timer::start(0, 60).unwrap();
        for n in 1..=3 {
            assert!(t.block(KEY_UP, n, || false, || true, || panic!()));
        }
        assert!(!t.block(KEY_DOWN, 4, || false, || false, || false));
    }

    #[test]
    fn native_quartz_events_are_filtered_without_posting() {
        unsafe extern "C" {
            fn CGEventCreateKeyboardEvent(source: Handle, key: u16, down: bool) -> Handle;
            fn CGEventGetType(event: Handle) -> u32;
        }
        let mut timer = Timer::start(0, 60).unwrap();
        // Exercise Quartz key-code extraction, including real Escape key releases.
        for (i, key) in [0, 53, 53, 53, 0].into_iter().enumerate() {
            for down in [true, false] {
                let event = unsafe { CGEventCreateKeyboardEvent(null_mut(), key, down) };
                assert!(!event.is_null());
                let kind = unsafe { CGEventGetType(event) };
                assert_eq!(kind, if down { KEY_DOWN } else { KEY_UP });
                let output = filter_event(&mut timer, kind, event, i as u64 * 100, || false);
                assert_eq!(output, if i == 4 { event } else { null_mut() });
                unsafe { CFRelease(event) };
            }
        }
    }
}
