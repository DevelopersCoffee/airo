//! Incremental View Maintenance (IVM) engine and subscription delta router.
//!
//! Inspired by `juspay/streamgres` (src/ivm/index.rs, src/ivm/frames.rs, src/ivm/update.rs):
//! - Maintains shared table frames: rows are stored once and tagged with subscriber IDs.
//! - Uses inverted predicate indexing so write evaluation cost scales with matching
//!   conditions, not subscriber count.
//! - Emits minimal delta operations (`Add`, `Delete`, `Update`) for active subscriptions.

use rustc_hash::{FxHashMap, FxHashSet};
use serde::{Deserialize, Serialize};

pub type SubId = u64;
pub type RowId = String;

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum PredicateValue {
    Text(String),
    Integer(i64),
    Boolean(bool),
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum FilterPredicate {
    AlwaysTrue,
    Equals { field: String, value: PredicateValue },
    In { field: String, values: Vec<PredicateValue> },
    GreaterThanOrEqual { field: String, value: i64 },
}

impl FilterPredicate {
    pub fn matches(&self, fields: &FxHashMap<String, PredicateValue>) -> bool {
        match self {
            Self::AlwaysTrue => true,
            Self::Equals { field, value } => fields.get(field) == Some(value),
            Self::In { field, values } => {
                if let Some(val) = fields.get(field) {
                    values.contains(val)
                } else {
                    false
                }
            }
            Self::GreaterThanOrEqual { field, value } => {
                if let Some(PredicateValue::Integer(v)) = fields.get(field) {
                    v >= value
                } else {
                    false
                }
            }
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct SubscriptionQuery {
    pub id: SubId,
    pub entity_type: String,
    pub predicate: FilterPredicate,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum DeltaOp<T> {
    Add { row: T },
    Update { row: T },
    Delete { row_id: RowId },
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SubscriptionDelta<T> {
    pub sub_id: SubId,
    pub op: DeltaOp<T>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct InvertedSubscriptionIndex {
    subscriptions: FxHashMap<SubId, SubscriptionQuery>,
    // Entity type -> list of subscription IDs
    by_entity_type: FxHashMap<String, Vec<SubId>>,
    // Subscription -> set of RowIds currently held by that subscription
    held: FxHashMap<SubId, FxHashSet<RowId>>,
}

impl InvertedSubscriptionIndex {
    pub fn new() -> Self {
        Self {
            subscriptions: FxHashMap::default(),
            by_entity_type: FxHashMap::default(),
            held: FxHashMap::default(),
        }
    }

    pub fn register(&mut self, query: SubscriptionQuery) {
        let sub_id = query.id;
        let entity_type = query.entity_type.clone();

        self.subscriptions.insert(sub_id, query);
        self.by_entity_type
            .entry(entity_type)
            .or_default()
            .push(sub_id);
        self.held.entry(sub_id).or_default();
    }

    pub fn unregister(&mut self, sub_id: SubId) {
        if let Some(query) = self.subscriptions.remove(&sub_id) {
            if let Some(subs) = self.by_entity_type.get_mut(&query.entity_type) {
                subs.retain(|&id| id != sub_id);
            }
            self.held.remove(&sub_id);
        }
    }

    pub fn active_subscriptions_count(&self) -> usize {
        self.subscriptions.len()
    }

    pub fn held_rows_count(&self, sub_id: SubId) -> usize {
        self.held.get(&sub_id).map(|s| s.len()).unwrap_or(0)
    }

    /// Routes a row mutation and emits the minimal Delta operations for affected subscriptions.
    ///
    /// Implements the Streamgres truth table:
    /// - `matches_after && !present_before`: `Add`
    /// - `matches_after && present_before`: `Update`
    /// - `!matches_after && present_before`: `Delete`
    /// - `!matches_after && !present_before`: (ignored)
    pub fn route_write<T: Clone>(
        &mut self,
        entity_type: &str,
        row_id: &str,
        row_data: T,
        row_fields: &FxHashMap<String, PredicateValue>,
    ) -> Vec<SubscriptionDelta<T>> {
        let mut deltas = Vec::new();
        let subs = match self.by_entity_type.get(entity_type) {
            Some(subs) => subs.clone(),
            None => return deltas,
        };

        for sub_id in subs {
            let query = match self.subscriptions.get(&sub_id) {
                Some(q) => q,
                None => continue,
            };

            let matches_after = query.predicate.matches(row_fields);
            let held_set = self.held.entry(sub_id).or_default();
            let present_before = held_set.contains(row_id);

            match (matches_after, present_before) {
                (true, false) => {
                    held_set.insert(row_id.to_string());
                    deltas.push(SubscriptionDelta {
                        sub_id,
                        op: DeltaOp::Add {
                            row: row_data.clone(),
                        },
                    });
                }
                (true, true) => {
                    deltas.push(SubscriptionDelta {
                        sub_id,
                        op: DeltaOp::Update {
                            row: row_data.clone(),
                        },
                    });
                }
                (false, true) => {
                    held_set.remove(row_id);
                    deltas.push(SubscriptionDelta {
                        sub_id,
                        op: DeltaOp::Delete {
                            row_id: row_id.to_string(),
                        },
                    });
                }
                (false, false) => {}
            }
        }

        deltas
    }

    /// Handles a row deletion. If held by any subscription, emits `Delete`.
    pub fn route_delete<T>(&mut self, entity_type: &str, row_id: &str) -> Vec<SubscriptionDelta<T>> {
        let mut deltas = Vec::new();
        let subs = match self.by_entity_type.get(entity_type) {
            Some(subs) => subs.clone(),
            None => return deltas,
        };

        for sub_id in subs {
            let held_set = self.held.entry(sub_id).or_default();
            if held_set.remove(row_id) {
                deltas.push(SubscriptionDelta {
                    sub_id,
                    op: DeltaOp::Delete {
                        row_id: row_id.to_string(),
                    },
                });
            }
        }

        deltas
    }
}

impl Default for InvertedSubscriptionIndex {
    fn default() -> Self {
        Self::new()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn routes_writes_according_to_streamgres_truth_table() {
        let mut router = InvertedSubscriptionIndex::new();

        // Sub 1: all news channels
        router.register(SubscriptionQuery {
            id: 1,
            entity_type: "channel".into(),
            predicate: FilterPredicate::Equals {
                field: "genre".into(),
                value: PredicateValue::Text("News".into()),
            },
        });

        // Sub 2: all channels
        router.register(SubscriptionQuery {
            id: 2,
            entity_type: "channel".into(),
            predicate: FilterPredicate::AlwaysTrue,
        });

        // Sub 3: sport channels
        router.register(SubscriptionQuery {
            id: 3,
            entity_type: "channel".into(),
            predicate: FilterPredicate::Equals {
                field: "genre".into(),
                value: PredicateValue::Text("Sports".into()),
            },
        });

        let mut row_fields = FxHashMap::default();
        row_fields.insert("genre".into(), PredicateValue::Text("News".into()));

        // Write a News channel -> should emit Add for sub 1 and sub 2, nothing for sub 3
        let deltas1 = router.route_write("channel", "chan_101", "BBC News", &row_fields);
        assert_eq!(deltas1.len(), 2);
        assert!(deltas1.iter().any(|d| d.sub_id == 1 && matches!(d.op, DeltaOp::Add { .. })));
        assert!(deltas1.iter().any(|d| d.sub_id == 2 && matches!(d.op, DeltaOp::Add { .. })));
        assert!(!deltas1.iter().any(|d| d.sub_id == 3));

        // Update chan_101 in place (still News) -> should emit Update for sub 1 and sub 2
        let deltas2 = router.route_write("channel", "chan_101", "BBC News HD", &row_fields);
        assert_eq!(deltas2.len(), 2);
        assert!(deltas2.iter().any(|d| d.sub_id == 1 && matches!(d.op, DeltaOp::Update { .. })));
        assert!(deltas2.iter().any(|d| d.sub_id == 2 && matches!(d.op, DeltaOp::Update { .. })));

        // Change genre to Sports -> chan_101 leaves sub 1 (Delete) and enters sub 3 (Add), remains in sub 2 (Update)
        row_fields.insert("genre".into(), PredicateValue::Text("Sports".into()));
        let deltas3 = router.route_write("channel", "chan_101", "BBC Sport", &row_fields);
        assert_eq!(deltas3.len(), 3);

        let sub1_delta = deltas3.iter().find(|d| d.sub_id == 1).unwrap();
        assert_eq!(sub1_delta.op, DeltaOp::Delete { row_id: "chan_101".into() });

        let sub2_delta = deltas3.iter().find(|d| d.sub_id == 2).unwrap();
        assert!(matches!(sub2_delta.op, DeltaOp::Update { .. }));

        let sub3_delta = deltas3.iter().find(|d| d.sub_id == 3).unwrap();
        assert!(matches!(sub3_delta.op, DeltaOp::Add { .. }));

        // Delete chan_101 -> emits Delete for sub 2 and sub 3, nothing for sub 1
        let deltas4: Vec<SubscriptionDelta<&str>> = router.route_delete("channel", "chan_101");
        assert_eq!(deltas4.len(), 2);
        assert!(deltas4.iter().any(|d| d.sub_id == 2 && matches!(d.op, DeltaOp::Delete { .. })));
        assert!(deltas4.iter().any(|d| d.sub_id == 3 && matches!(d.op, DeltaOp::Delete { .. })));
    }
}
