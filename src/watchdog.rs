//! A frozen UI must not keep showing a stale "cleaning" indicator.
//! This thread owns no input handles, and exists only while cleaning.
use std::{
    sync::mpsc::{self, RecvTimeoutError, SyncSender, TrySendError},
    thread,
    time::{Duration, Instant},
};

const LIMIT: Duration = Duration::from_secs(3);

pub struct Watchdog(SyncSender<Instant>);

impl Watchdog {
    pub fn start() -> std::io::Result<Self> {
        Self::with_limit(LIMIT)
    }

    fn with_limit(limit: Duration) -> std::io::Result<Self> {
        let (sender, receiver) = mpsc::sync_channel::<Instant>(1);
        thread::Builder::new()
            .name("safety timer".into())
            .spawn(move || {
                let mut last = Instant::now();
                loop {
                    match receiver.recv_timeout(limit.saturating_sub(last.elapsed())) {
                        Ok(tick) => last = tick,
                        Err(RecvTimeoutError::Disconnected) => return,
                        Err(RecvTimeoutError::Timeout) => {
                            // Avoid exit handlers that may need locks held by the stalled UI.
                            unsafe extern "C" {
                                fn _exit(status: i32) -> !;
                            }
                            unsafe { _exit(70) }
                        }
                    }
                }
            })?;
        Ok(Self(sender))
    }

    pub fn pulse(&self) -> bool {
        !matches!(
            self.0.try_send(Instant::now()),
            Err(TrySendError::Disconnected(_))
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stalled_ui_exits_and_normal_stop_cancels() {
        // A real process exit is tested only in a disposable child with no event tap.
        const CHILD: &str = "KEYRINSE_TEST_CHILD";
        if let Ok(mode) = std::env::var(CHILD) {
            let guard = Watchdog::with_limit(Duration::from_millis(150)).unwrap();
            assert!(guard.pulse());
            if mode == "stop" {
                drop(guard);
            }
            thread::sleep(Duration::from_millis(500));
            return;
        }
        for (mode, code) in [("stop", 0), ("hang", 70)] {
            let status = std::process::Command::new(std::env::current_exe().unwrap())
                .args([
                    "--exact",
                    "watchdog::tests::stalled_ui_exits_and_normal_stop_cancels",
                ])
                .env(CHILD, mode)
                .status()
                .unwrap();
            assert_eq!(status.code(), Some(code));
        }
    }
}
