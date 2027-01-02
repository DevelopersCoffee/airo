//! Streamgres-inspired 2x Window Buffer for bounded query windows, virtualized lists, and IVM.
//!
//! Inspired by `juspay/streamgres` (src/ivm/window.rs):
//! For an `ORDER BY` + `LIMIT N` query, a window buffer maintains up to `2 * N` rows.
//! It publishes an admission boundary (the worst held row) once capacity is reached.
//! Writes that cannot beat the admission boundary are rejected in O(1).
//! If deletions cause held rows to drop below `N`, a refill signal is returned so the caller
//! can pull another batch from storage without stalling the interactive pipeline.

use std::cmp::Ordering;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct WindowSpec {
    pub target_limit: usize,
    pub buffer_capacity: usize,
}

impl WindowSpec {
    pub fn new(target_limit: usize) -> Self {
        let buffer_capacity = target_limit.saturating_mul(2);
        Self {
            target_limit,
            buffer_capacity,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum WindowMutationResult<T> {
    Admitted { evicted: Option<T> },
    Rejected,
    Updated { evicted: Option<T> },
    Removed { refill_needed: bool },
}

pub struct WindowBuffer<T, K, C>
where
    K: Eq + std::hash::Hash + Clone,
    C: Fn(&T, &T) -> Ordering,
{
    spec: WindowSpec,
    items: Vec<T>,
    key_extractor: fn(&T) -> K,
    comparator: C,
}

impl<T, K, C> WindowBuffer<T, K, C>
where
    T: Clone,
    K: Eq + std::hash::Hash + Clone,
    C: Fn(&T, &T) -> Ordering,
{
    pub fn new(target_limit: usize, key_extractor: fn(&T) -> K, comparator: C) -> Self {
        Self {
            spec: WindowSpec::new(target_limit),
            items: Vec::with_capacity(target_limit.saturating_mul(2)),
            key_extractor,
            comparator,
        }
    }

    pub fn target_limit(&self) -> usize {
        self.spec.target_limit
    }

    pub fn len(&self) -> usize {
        self.items.len()
    }

    pub fn is_empty(&self) -> bool {
        self.items.is_empty()
    }

    pub fn admission_boundary(&self) -> Option<&T> {
        if self.items.len() >= self.spec.buffer_capacity {
            self.items.last()
        } else {
            None
        }
    }

    pub fn visible_rows(&self) -> &[T] {
        let end = self.spec.target_limit.min(self.items.len());
        &self.items[..end]
    }

    pub fn buffer_rows(&self) -> &[T] {
        &self.items
    }

    pub fn upsert(&mut self, item: T) -> WindowMutationResult<T> {
        let key = (self.key_extractor)(&item);

        // Check if item already exists in buffer
        if let Some(pos) = self.items.iter().position(|it| (self.key_extractor)(it) == key) {
            self.items.remove(pos);
            let idx = self.find_insertion_index(&item);
            self.items.insert(idx, item);

            let mut evicted = None;
            if self.items.len() > self.spec.buffer_capacity {
                evicted = self.items.pop();
            }
            return WindowMutationResult::Updated { evicted };
        }

        // New item: check admission boundary if full
        if self.items.len() >= self.spec.buffer_capacity {
            let worst = self.items.last().unwrap();
            if (self.comparator)(&item, worst) != Ordering::Less {
                // Item is worse than or equal to the worst held item
                return WindowMutationResult::Rejected;
            }
        }

        let idx = self.find_insertion_index(&item);
        self.items.insert(idx, item);

        let mut evicted = None;
        if self.items.len() > self.spec.buffer_capacity {
            evicted = self.items.pop();
        }

        WindowMutationResult::Admitted { evicted }
    }

    pub fn remove(&mut self, key: &K) -> WindowMutationResult<T> {
        if let Some(pos) = self.items.iter().position(|it| &(self.key_extractor)(it) == key) {
            self.items.remove(pos);
            let refill_needed = self.items.len() < self.spec.target_limit;
            WindowMutationResult::Removed { refill_needed }
        } else {
            WindowMutationResult::Rejected
        }
    }

    fn find_insertion_index(&self, item: &T) -> usize {
        match self.items.binary_search_by(|probe| (self.comparator)(probe, item)) {
            Ok(idx) => idx,
            Err(idx) => idx,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[derive(Clone, Debug, PartialEq, Eq)]
    struct ChannelEntry {
        id: String,
        score: i64,
    }

    fn sort_channel(a: &ChannelEntry, b: &ChannelEntry) -> Ordering {
        b.score.cmp(&a.score).then_with(|| a.id.cmp(&b.id))
    }

    fn channel_key(c: &ChannelEntry) -> String {
        c.id.clone()
    }

    #[test]
    fn buffer_admits_up_to_capacity_and_evicts_worst() {
        // target limit = 2, capacity = 4
        let mut window = WindowBuffer::new(2, channel_key, sort_channel);

        assert_eq!(window.target_limit(), 2);
        assert!(window.is_empty());

        let c1 = ChannelEntry { id: "c1".into(), score: 10 };
        let c2 = ChannelEntry { id: "c2".into(), score: 20 };
        let c3 = ChannelEntry { id: "c3".into(), score: 30 };
        let c4 = ChannelEntry { id: "c4".into(), score: 40 };

        assert_eq!(window.upsert(c1.clone()), WindowMutationResult::Admitted { evicted: None });
        assert_eq!(window.upsert(c2.clone()), WindowMutationResult::Admitted { evicted: None });
        assert_eq!(window.upsert(c3.clone()), WindowMutationResult::Admitted { evicted: None });
        assert_eq!(window.upsert(c4.clone()), WindowMutationResult::Admitted { evicted: None });

        assert_eq!(window.len(), 4);
        assert_eq!(window.visible_rows(), &[c4.clone(), c3.clone()]);
        assert_eq!(window.admission_boundary(), Some(&c1));

        // Attempt to insert an item worse than c1 (score 5 < 10)
        let c_worst = ChannelEntry { id: "c_worst".into(), score: 5 };
        assert_eq!(window.upsert(c_worst), WindowMutationResult::Rejected);
        assert_eq!(window.len(), 4);

        // Insert an item better than c1 (score 25)
        let c_better = ChannelEntry { id: "c_better".into(), score: 25 };
        assert_eq!(
            window.upsert(c_better.clone()),
            WindowMutationResult::Admitted { evicted: Some(c1.clone()) }
        );
        assert_eq!(window.len(), 4);
        assert_eq!(window.visible_rows(), &[c4.clone(), c3.clone()]);
    }

    #[test]
    fn removing_below_limit_triggers_refill() {
        let mut window = WindowBuffer::new(2, channel_key, sort_channel);
        window.upsert(ChannelEntry { id: "c1".into(), score: 10 });
        window.upsert(ChannelEntry { id: "c2".into(), score: 20 });
        window.upsert(ChannelEntry { id: "c3".into(), score: 30 });

        // Currently len = 3 > target_limit (2)
        let res1 = window.remove(&"c3".to_string());
        assert_eq!(res1, WindowMutationResult::Removed { refill_needed: false });
        assert_eq!(window.len(), 2);

        // Next remove drops len to 1 < target_limit (2) -> refill needed
        let res2 = window.remove(&"c2".to_string());
        assert_eq!(res2, WindowMutationResult::Removed { refill_needed: true });
        assert_eq!(window.len(), 1);
    }
}
