# AMBA AXI4 Bus Protocol and DMA Controller Integration

## 1. Project Overview

This project implements a complete **AMBA AXI4 (Full AXI)** bus protocol interface and integrates it with a high-throughput **Direct Memory Access (DMA) Controller** for autonomous memory-to-memory data transfers. The entire architecture enforces strictly in-order transaction and response completion.

---

## 2. System Architecture

```mermaid
graph LR
    subgraph Host_CPU [Host / CPU]
        APB_M[Host APB Interface]
    end

    subgraph AMBA_System [AMBA System Top]
        DMA[DMA Controller]
        IC[AXI Interconnect]
        RAM[AXI4 Slave Memory]

        APB_M -->|APB Configuration| DMA
        DMA -->|AXI4 Master Interface| IC
        IC -->|AXI4 Slave Interface| RAM
        DMA -->|DMA IRQ / Interrupt| Host_CPU
    end
```

---

## 3. Module Descriptions

### 3.1 AXI4 Full Master (`axi_full_master.v`)
- Implements 5 independent AXI4 channels:
  - **Write Address (AW)**: Supports burst length `AWLEN` (0 to 15 for 1–16 beats), `AWSIZE`, `AWBURST` (`INCR`), `AWID`.
  - **Write Data (W)**: Transmits `WDATA` with byte write strobes (`WSTRB[3:0]`) and burst boundary indicator `WLAST`.
  - **Write Response (B)**: Handles `BRESP` (`OKAY` / `SLVERR`) and `BID`.
  - **Read Address (AR)**: Supports `ARLEN` (0 to 15), `ARSIZE`, `ARBURST` (`INCR`), `ARID`.
  - **Read Data (R)**: Receives `RDATA` with `RLAST` assertion and `RRESP`.
- Enforces strictly in-order transaction ordering with two-way `VALID`/`READY` handshaking.

### 3.2 AXI4 Full Slave (`axi_full_slave.v`)
- Multi-beat `INCR` burst read and write handling.
- Integrated 4KB high-speed RAM memory array (1024 words x 32-bit).
- Address auto-incrementing per burst beat with byte-selective write strobes (`WSTRB`).
- Generates `RLAST` on the final read beat and issues standard `OKAY` / `SLVERR` responses.

### 3.3 DMA Controller (`dma_controller.v`)
- Configured via memory-mapped APB slave registers:
  | Offset | Register Name | Description | Access |
  | :--- | :--- | :--- | :--- |
  | `0x00` | `SRC_ADDR` | Source Memory Address | R/W |
  | `0x04` | `DST_ADDR` | Destination Memory Address | R/W |
  | `0x08` | `TRANSFER_LEN` | Total Transfer Length in beats (1 to 256) | R/W |
  | `0x0C` | `BURST_CONFIG` | Configurable burst size (8, 16, 32-bit) & max burst beats (2, 4, 8, 16) | R/W |
  | `0x10` | `CTRL` | Control (Bit 0 = Start, Bit 1 = Soft Reset) | R/W |
  | `0x14` | `STATUS` | Status Flags (Bit 0 = Busy, Bit 1 = Done, Bit 2 = Error) | R Only |
- **Burst Chunking Engine**: Automatically partitions large transfers (up to 256 beats) into AXI-compliant bursts ($\le 16$ beats).
- **Internal Data FIFO**: 64-word dual-pointer FIFO buffering data words between burst read and burst write phases.
- **Hardware Interrupt**: Asserts `interrupt` upon complete transfer execution.

### 3.4 AXI Interconnect (`axi_interconnect.v`)
- Pass-through routing connecting the DMA Controller master channels to the system memory slave.

### 3.5 System Top-Level (`amba_system_top.v`)
- Wires the APB Host configuration interface, DMA Controller, AXI Interconnect, and System Memory Slave.

---

## 4. Verification & Simulation

### 4.1 Testbenches Included
- **`axi_full_tb.v`**: Protocol-level testbench validating 1-beat, 4-beat, 8-beat, 16-beat `INCR` bursts, back-to-back bursts, strobe handling, and data ordering.
- **`amba_system_tb.v`**: System-level integration testbench configuring the DMA over APB, running full 64-beat bulk memory-to-memory transfers, and non-aligned 23-beat chunked transfers.

### 4.2 Simulation Waveforms
Below is the verification waveform showing the state transitions, burst handshakes, and transfer completion:

![DMA FSM Waveform Testbench](DMA_FSM_Waveform_Testbench.png)

---

## 5. File Structure

```text
AMBA_AXI/
├── amba_system_tb.v        # System-level memory-to-memory DMA verification testbench
├── amba_system_top.v       # Top-level integration module
├── axi_full_master.v       # Full AXI4 Master module with burst support
├── axi_full_slave.v        # Full AXI4 Slave module with RAM storage
├── axi_full_tb.v           # Protocol-level AXI4 testbench
├── axi_interconnect.v      # AXI interconnect module
├── dma_controller.v        # DMA Controller with APB interface and chunking FSM
├── DESIGN_REPORT.md        # Detailed engineering report
├── DMA_FSM_Waveform_Testbench.png # Simulation waveform capture
└── README.md               # Project documentation
```
