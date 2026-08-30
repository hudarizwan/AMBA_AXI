# AMBA AXI4 Protocol & DMA Controller Integration Design Report

## 1. Executive Summary

This project implements a high-performance AMBA AXI4 bus architecture integrated with a Direct Memory Access (DMA) controller for autonomous memory-to-memory data transfers.

The design extends basic single-beat AXI-Lite interfaces into a fully compliant **Full AXI4 (AXI4-Full)** interface supporting multi-beat incrementing (`INCR`) bursts up to 16 beats per transaction and bulk transfers up to 256 beats partitioned automatically by the DMA engine.

---

## 2. System Architecture

```mermaid
graph LR
    subgraph Host / CPU
        APB_M[Host APB Master]
    end

    subgraph AMBA System Top
        DMA[DMA Controller]
        IC[AXI Interconnect]
        RAM[AXI4 Slave Memory 4KB]
        
        APB_M -->|APB Configuration Bus| DMA
        DMA -->|AXI4 Master Interface| IC
        IC -->|AXI4 Slave Interface| RAM
        DMA -->|Interrupt Signal| APB_M
    end
```

---

## 3. Module Specifications & Interfaces

### 3.1 Full AXI Master (`axi_full_master.v`)
- **Channels**: 5 independent AXI4 channels (`AW`, `W`, `B`, `AR`, `R`).
- **Burst Modes**: `INCR` (2'b01) with configurable lengths from 1 to 16 beats (`AxLEN = 0 to 15`).
- **Data/Address Width**: 32-bit Address, 32-bit Data with 4-bit byte strobes (`WSTRB`).
- **Handshaking**: Compliant `VALID`/`READY` two-way handshakes with `WLAST` on write bursts and `RLAST` on read bursts.
- **Ordering**: Strictly in-order transaction and response tracking with zero deadlock risk.

### 3.2 Full AXI Slave (`axi_full_slave.v`)
- **Storage**: Integrated 4KB (1024 x 32-bit) high-speed memory array.
- **Address Generation**: Automatic INCR address computation for consecutive beats in a burst.
- **Byte Enables**: Per-byte write granularity based on `WSTRB[3:0]`.
- **Response**: Issues standard `OKAY` (2'b00) write response on `B` channel and read response on `R` channel.

### 3.3 DMA Controller (`dma_controller.v`)
- **Host Control**: APB Slave interface with memory-mapped configuration registers:
  | Address Offset | Register Name | Description | Access |
  | :--- | :--- | :--- | :--- |
  | `0x00` | `SRC_ADDR` | Source Memory Address | R/W |
  | `0x04` | `DST_ADDR` | Destination Memory Address | R/W |
  | `0x08` | `TRANSFER_LEN` | Total transfer length in 32-bit words (1 to 256) | R/W |
  | `0x0C` | `BURST_SIZE` | Maximum beats per AXI burst (2, 4, 8, 16) | R/W |
  | `0x10` | `CTRL` | Control: Bit[0] = Start transfer, Bit[1] = Soft Reset | R/W |
  | `0x14` | `STATUS` | Status: Bit[0] = Busy, Bit[1] = Done, Bit[2] = Error | R Only |
- **Burst Chunking Engine**: Automatically decomposes arbitrary transfer lengths into standard AXI4 bursts (≤ 16 beats).
- **Internal Buffering**: 64-word dual-pointer FIFO for buffering burst data between read and write phases.
- **Interrupts**: Level-asserted `interrupt` and `done` flag assertion upon transfer completion.

---

## 4. Finite State Machines (FSMs)

### 4.1 DMA Controller FSM

```mermaid
stateDiagram-v2
    [*] --> DMA_IDLE
    DMA_IDLE --> DMA_CALC_CHUNK : CTRL[0] == 1 && LEN > 0
    DMA_CALC_CHUNK --> DMA_ISSUE_READ : remaining_beats > 0
    DMA_CALC_CHUNK --> DMA_COMPLETE : remaining_beats == 0
    DMA_ISSUE_READ --> DMA_WAIT_READ : user_start_read asserted
    DMA_WAIT_READ --> DMA_ISSUE_WRITE : user_read_done & FIFO filled
    DMA_ISSUE_WRITE --> DMA_WAIT_WRITE : user_start_write asserted
    DMA_WAIT_WRITE --> DMA_CALC_CHUNK : user_write_done (Update Addrs & Decrement Beats)
    DMA_COMPLETE --> DMA_IDLE : Assert Interrupt & Done flag
```

---

## 5. Verification & Test Plan

### 5.1 Protocol-Level Testbench (`axi_full_tb.v`)
1. **Single-Beat Transfer**: 1-beat read/write test checking exact data match.
2. **4-Beat INCR Burst**: Multi-beat transaction validating address incrementing.
3. **8-Beat INCR Burst**: Mid-length burst checking strobe handling and timing.
4. **16-Beat Max Burst**: Maximum standard AXI4 burst checking `WLAST` and `RLAST`.
5. **Back-to-Back Bursts**: Stress testing write immediately followed by read without bus idle cycles.

### 5.2 System-Level Integration Testbench (`amba_system_tb.v`)
1. **APB Register Verification**: Reads and writes to `SRC_ADDR`, `DST_ADDR`, `LEN`, `BURST_SIZE`.
2. **64-Beat Bulk Transfer**: Pre-loads source memory at `0x00000100`, transfers 64 beats (4 x 16-beat bursts) to `0x00000400`, waits for interrupt, and performs word-by-word integrity checks.
3. **Chunking Boundary Test**: 23-beat transfer with 8-beat max burst size (partitioned into 8 + 8 + 7 beats) verifying correct non-aligned chunking.

---

## 6. Deliverables Summary Table

| Deliverable | File | Status |
| :--- | :--- | :--- |
| Full AXI Master RTL | [`axi_full_master.v`](file:///c:/Users/dell/Desktop/AMBA_axi/axi_full_master.v) | Completed |
| Full AXI Slave RTL | [`axi_full_slave.v`](file:///c:/Users/dell/Desktop/AMBA_axi/axi_full_slave.v) | Completed |
| DMA Controller RTL | [`dma_controller.v`](file:///c:/Users/dell/Desktop/AMBA_axi/dma_controller.v) | Completed |
| AXI Interconnect RTL | [`axi_interconnect.v`](file:///c:/Users/dell/Desktop/AMBA_axi/axi_interconnect.v) | Completed |
| AMBA System Top RTL | [`amba_system_top.v`](file:///c:/Users/dell/Desktop/AMBA_axi/amba_system_top.v) | Completed |
| Full AXI Testbench | [`axi_full_tb.v`](file:///c:/Users/dell/Desktop/AMBA_axi/axi_full_tb.v) | Completed |
| System Integration TB | [`amba_system_tb.v`](file:///c:/Users/dell/Desktop/AMBA_axi/amba_system_tb.v) | Completed |
| Design Report Document | [`DESIGN_REPORT.md`](file:///c:/Users/dell/Desktop/AMBA_axi/DESIGN_REPORT.md) | Completed |
