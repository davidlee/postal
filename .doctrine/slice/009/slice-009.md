# Warn on Postal registration failure and recover with codex resume

## User Impact

Show the failure reason and recovery instructions for three seconds before continuing. Let users reopen a thread with codex resume and understand a missing socket from the MCP error.

## Context

Plain Codex started without messaging once. A fresh launch worked. Cause unknown. The resume wrapper bypassed registration.

## Scope & Objectives

Cover launcher failure reporting, Codex shell routing, MCP diagnostics, installation guidance and tests. Preserve DEC-013 silent declines and environment order.

## Non-Goals

Changing broker identity, nested registration or one-shot CLI behaviour. No claim to fix the transient cause.

## Verification

Exercise success, decline, failure and resume with fixtures and check the live installed path separately. Check actual delay and message count.
