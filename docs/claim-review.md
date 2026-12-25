# Review of the paid-claim path

Read-only review of `post.rs`, `pay.rs`, `session.rs`, `tools/pay.sh`, `tools/claim.py` and the judge in `chain/`, at
commit 4912f7c (`module/`, `chain/` and these scripts are the same at dc7df9f). Nothing was posted to a chain. The
payment tests use a stand-in for `blockchain_module`. No live run was made, so what the real chain and node do is read
from their source and not observed.

No way was found to win without the item's key, to forge a winning verdict, or to get a verdict before finality.

## Running the tests

Each test asserts the safe behaviour and fails today. They are marked ignored, so the normal run stays green.

    cd module/rust-lib/core
    cargo test --offline --no-fail-fast -- --ignored

On 2026-12-25 all 18 failed and the 52 existing tests passed. A fix should remove the `ignore` line of its test.

## Findings, worst first

"Test" names a test in `module/rust-lib/core/tests/review_*.rs`. "Read" means found by reading only.

### 1. Critical: a claim's channel can be taken from the mempool, and the player is then told the claim is final

`pay.rs` `on_chain` asks only whether the channel exists. The channel id is visible in the unmined transaction. Anyone
who inscribes to it first owns the channel, and the victim's transaction becomes invalid. The victim's game then says
"final", erases the transaction and will not claim the item again. The attacker can do this to the winning claim.

- Test: `a_claim_is_not_final_when_someone_else_took_its_channel_first`
- Read, in node source 445493b: a missing channel with a zero parent accepts any signer. The test assumes it.
- Fix: count a claim as on chain only if the channel's `accredited_keys` is our signer, or our transaction hash is in a
  final block. Otherwise pay again in a new channel.

### 2. High: a player who worked every item can copy a claim and get in first

The claim carries the item's public key in clear. Working all 217 items takes about 40 minutes on one core. After that,
a bot reads pending claims, signs its own claim for the same item and gets it in first. `design.md` says a claim cannot
be copied: that holds only against players who have not done the work. It also lets a bot pay once per honest guess
instead of the 109 claims the design counts on.

- Tests: `a_rival_who_reads_the_mempool_cannot_get_in_front_with_the_same_item`,
  `f1_a_bot_that_worked_every_item_cannot_overtake_a_claim_it_saw_in_the_mempool`
- Not verified: how often a copy lands first on the real chain. With finding 1 the original can simply be dropped.
- Fix: commit, then reveal. Inscribe a hash of the claim, reveal it when that is final, and order by the commitment.

### 3. High: claims, verdicts and payment records are not tied to one hunt

They name the world only. A reissue on the same building keeps the world name, the seed and therefore the item keys,
and `publish.sh` keeps the organiser key.

- An old claim is valid again, and anyone can inscribe it again: `a_claim_of_an_earlier_hunt_is_not_a_claim_of_this_hunt`,
  `f4_a_claim_made_for_an_earlier_hunt_in_the_same_building_is_not_a_claim_of_this_hunt`
- An old "not the treasure" verdict can be replayed, and it hides the later winning one from the game:
  `a_verdict_of_an_earlier_hunt_in_the_same_world_does_not_mark_the_item_empty`,
  `f5_a_verdict_of_an_earlier_hunt_cannot_be_replayed_to_hide_the_treasure_of_this_hunt`
- An item claimed in the last hunt cannot be claimed in the new one, and the game shows "claim sent" for ever:
  `a_new_hunt_in_the_same_world_can_claim_an_item_that_was_claimed_in_the_last_hunt`
- Read: `publish.sh` also reuses `.work/secret`, and the treasure is chosen from the secret and the world, so a second
  hunt on the same building has the same treasure item, which the first winner's verdict already showed.
- Fix: put `hunt.treasure` into the claim, the verdict and the name of the payments file, and make a new secret per hunt.

### 4. High: claims that took no work delay the winner's verdict

Any Ed25519 key passes as an item key, and verdicts are sent one at a time in board order. With N junk claims ahead,
the winner waits for N verdicts. The cost to the attacker is only the fee of each.

- Test: `f2_claims_that_took_no_work_cannot_hold_back_the_verdict_of_the_winner`
- Fix: send winning verdicts first, and have the organiser work all items once and ignore other keys.

### 5. Medium: a short fork or a slow wallet makes the game forget a claim that can still be mined, then pay again

After 12 steps without the input note, `pay.rs` deletes the record. The player claims again, and both transactions can
be mined. The steps are not time: every queued claim adds one, so 36 s can shrink to nothing.

- Tests: `a_short_fork_does_not_make_the_next_claim_forgotten_and_paid_twice`,
  `a_claim_that_can_still_be_mined_is_not_forgotten_and_paid_twice`
- Not verified: that a transaction with a missing input stays in the real mempool.
- Fix: keep the record until its inputs are spent by another transaction in a final block.

### 6. Medium: two saves at once can leave a broken progress file, which is then read as empty

All threads write the same temporary file without a lock. A file that does not parse becomes empty progress without a
message. No money is lost.

- Test: `saves_from_two_threads_never_leave_a_broken_progress_file`
- Fix: lock around the save, use a unique temporary name, and keep a file that does not parse.

### 7. Medium: the judge and `glassworks-chain read` can name different winners

The judge rejects a padded claim and `read` accepts it, so the public check can contradict the signed verdict.

- Test: `f6_the_judge_and_the_public_read_command_name_the_same_winner`
- Fix: move the check for the exact bytes into `Hunt::judge`.

### 8. Medium: blocks the node leaves out are never judged (read)

`finalized` in `chain/src/main.rs` does not check parent links or that the range ends at the last final block, and the
next slot only moves forward.

### 9. Medium: a node that stops answering hangs the judge (read)

The HTTP client has no timeout, and the chain read is awaited inside the only loop, so verdicts, saving and SIGTERM wait.
Fix: a timeout around the read.

For 8 and 9, `docs/claim-review/chain-review.rs` holds two tests with a stand-in node. **They have never run:** the
chain crate compiled here but its test program dies with SIGILL on this CPU, which has no ADX. To run them on a machine
with ADX, copy the file to `chain/src/review.rs`, add `#[cfg(test)] mod review;` to `main.rs`, and run
`cargo test review`. The stand-in's answers may need correcting first.

### 10. Medium: a player who pays cannot ask again for a lost verdict (read)

`resend` in `session.rs` returns early when there is a payer, so the judge's repeat path is never used, and the judge's
own retry is kept in memory only.

### 11. Medium: with `interim` on, claims are free (read)

Claims from messaging are judged at no cost to the player, up to 256 per player for 217 items. Do not use `interim` in
a hunt with a prize.

### 12. Medium: the payments file is not synced before the payment is sent

A file cut short by a crash stops the game at every start, and removing it by hand leads to a second payment.

- Test: `a_payments_file_cut_short_by_a_crash_does_not_stop_the_hunt_for_good` (shows the failed start; the missing
  sync is read)
- Fix: sync the file and its folder before the rename, and keep the previous file.

### Low

- "Final" compares the last final slot with the slot where the game first saw the claim, not the claim's block:
  `final_is_only_said_when_the_block_with_the_claim_is_final`
- `Post::sign` checks neither inputs nor fee, though `design.md` says it does. `pay.rs` does check, but
  `glassworks-cli sign` and `tools/claim.py` do not: `signing_refuses_a_fee_that_takes_the_whole_note`
- A saved `told` count ahead of the chain silences verdicts:
  `f3_a_restart_of_the_judge_whose_saved_count_is_ahead_of_the_chain_still_announces_the_winner`
- A signature in upper case still passes, so a claim has two spellings: `f7_a_claim_has_exactly_one_spelling`
- A failed chain read starts again from `from_slot` (read).

## Checked and found safe

- A copied proof fails under another player; weak keys are rejected.
- A winning verdict needs the organiser's signature and a salt and key that fit the commitment.
- The game signs only its own claim, with change to its own wallet, at most 10,000 in fee.
- A crash between saving and sending sends the same transaction again, not a second one.
- Nothing from the network can order a claim, and the agent's tools cannot claim.
- With a payer, claims never go over messaging.
- No salt or answer is in logs, state files or git; the salt appears only in a winning verdict after finality.
- Hostile inscriptions: large ones are dropped before parsing, and no way to crash the judge was found.
