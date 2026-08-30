# Lab Task: AMBA AXI4 Bus Protocol and DMA Controller Integration

## 1. Task Objective

This lab task involves extending an AXI-Lite interface into a full **AMBA AXI4** bus protocol and integrating it with a high-performance **Direct Memory Access (DMA) Controller** for memory-to-memory transfers. The architecture enforces strictly in-order transaction completion.

---

## 2. Architecture & Design

### 2.1 AXI4 Full Protocol Implementation
- **5 Independent Channels**:
  - **Write Address (AW)**: Supports burst length (`AWLEN` 0 to 15 for 1 to 16 beats), `AWSIZE`, `AWBURST` (`INCR`), and transaction IDs.
  - **Write Data (W)**: Streams write data beats with byte strobes (`WSTRB[3:0]`) and last beat indicator (`WLAST`).
  - **Write Response (B)**: Receives status response (`BRESP = OKAY / SLVERR`).
  - **Read Address (AR)**: Supports burst length (`ARLEN` 0 to 15), `ARSIZE`, `ARBURST` (`INCR`), and transaction IDs.
  - **Read Data (R)**: Streams read data beats with `RLAST` assertion on the final beat and status response (`RRESP`).

### 2.2 DMA Controller & Configuration
- **APB Configuration Interface**:
  | Offset | Register Name | Description | Access |
  | :--- | :--- | :--- | :--- |
  | `0x00` | `SRC_ADDR` | Starting source memory address | R/W |
  | `0x04` | `DST_ADDR` | Starting destination memory address | R/W |
  | `0x08` | `TRANSFER_LEN` | Total transfer length in beats (1 to 256) | R/W |
  | `0x0C` | `BURST_CONFIG` | Configurable burst length (2, 4, 8, 16 beats) and beat transfer size (8-bit, 16-bit, 32-bit) | R/W |
  | `0x10` | `CTRL` | Control: Bit 0 = Start transfer, Bit 1 = Soft Reset | R/W |
  | `0x14` | `STATUS` | Status: Bit 0 = Busy, Bit 1 = Done, Bit 2 = Error | R Only |

- **Multi-Burst Chunking**: Automatically breaks bulk transfers (up to 256 beats) into AXI-compliant bursts ($\le 16$ beats).
- **Internal Data FIFO**: Synchronous FIFO buffer decoupling read and write channels.
- **Hardware Interrupt**: Asserts `interrupt` line when transfer completes.

---

## 3. Simulation & Verification

### 3.1 Protocol Verification (`axi_full_tb.v`)
- Tests 1-beat, 4-beat, 8-beat, and 16-beat `INCR` bursts.
- Verifies `WLAST`, `RLAST`, address alignment, and in-order completion.

#### Simulation Waveform: Full AXI Protocol
<!-- Add Full AXI Protocol waveform screenshot here -->
![Full AXI Protocol Waveform](DMA_FSM_Waveform_Testbench.png)

#### Testbench Output:
<!-- Add Full AXI testbench console output screenshot here -->


---

### 3.2 System & DMA Integration Verification (`amba_system_tb.v`)
- Tests APB register read and write operations.
- Verifies 64-beat memory-to-memory transfer with 16-beat burst chunking.
- Verifies 23-beat non-aligned transfer with 8-beat burst chunking (8 + 8 + 7 beats).
- Verifies destination data integrity and interrupt assertion.

#### Simulation Waveform: DMA Memory-to-Memory Transfer
<!-- Add DMA transfer waveform screenshot here -->


#### Testbench Output:
<!-- Add DMA testbench console output screenshot here -->


---

## 4. File Structure

```text
AMBA_AXI/
├── amba_system_tb.v        # System memory-to-memory DMA verification testbench
├── amba_system_top.v       # Top-level integration module
├── axi_full_master.v       # Full AXI4 Master module
├── axi_full_slave.v        # Full AXI4 Slave module with RAM storage
├── axi_full_tb.v           # Protocol-level AXI4 testbench
├── axi_interconnect.v      # AXI Interconnect module
├── dma_controller.v        # DMA Controller module
└── README.md               # Lab task documentation
```
