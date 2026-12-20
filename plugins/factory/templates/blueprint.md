---
title: <Name> Blueprint
date: <YYYY-MM-DD>
status: draft   # draft | problem-approved | proposal-approved | redlined | implementing | done
stakes: standard   # low | standard | high
---

# <Name>

## Problem

<!-- <= 1 page (~400 words). Approved before drafting Proposal. -->

### Audience & Context
- <Who is affected and what they need>

### Problem Statement
<What breaks or stalls today, grounded in observed evidence.>

1. **<Force 1>.** <Concrete constraint or failure mode>
2. **<Force 2>.** <Concrete constraint or failure mode>

### Objectives & Scope
- **OBJ-1 — <observable outcome> (#1)**
- **OBJ-2 — <observable outcome> (#2)**
- **Out of scope:** <Explicit exclusions>

### Invariants (Must Never Break)
- <Security, data, backward-compatibility, or operational invariant>

### Assumptions & Open Questions
- **<Topic>.** <Assumption or question and when it must resolve>

## Proposal

<!-- <= 1 page (~400 words). Functional and user-oriented; no file paths or stack details here. -->

1. **<Proposal 1>** — <Experience/behavior change> (OBJ-1)
2. **<Proposal 2>** — <Experience/behavior change> (OBJ-2)

## Implementation & Tolerances

### Done When (Machine-Verifiable Acceptance Criteria)
- OBJ-1: <Concrete test, command, HTTP response, or observable state>
- OBJ-2: <Concrete test, command, HTTP response, or observable state>

### Technical Plan
<Architecture, affected files, migration/rollback notes. Add `## Work Cells` only if 3+ decoupled parallel modules exist.>
