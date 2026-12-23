// =============================================================================
// File        : packet_switch_top.sv
// Author      : Or Yanko <github.com/or-yanko>
// Project     : sv-packet-switch-dv
//
// Description : 4x4 input-queued packet switch top module (Stage 1: single-word
//               arbitration without packet grant-locking).
//               Word format (33-bit): [32]=last, [31:30]=dest, [29:0]=payload.
// =============================================================================

