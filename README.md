# AMBA AXI4 Bus Protocol & DMA Controller Integration

## 1. Project Overview

This project implements a complete **AMBA AXI4 (Full)** bus infrastructure integrated with an **APB Slave interface** and a high-performance **Direct Memory Access (DMA) Controller** for memory-to-memory block transfers. 

The architecture supports configurable burst lengths up to 16 beats per burst, automatic burst chunking for transfers up to 256 beats, byte strobe handling, synchronous FIFO buffering, and in-order transaction completion with interrupt generation.

---

## 2. System Architecture & Block Diagram

```mermaid
graph LR
    subgraph Host / CPU
        APB_M[APB Master]
    end

    subgraph AMBA_SYSTEM_TOP["amba_system_top (DUT)"]
        subgraph DMA["DMA Controller (dma_controller.v)"]
            APB_IF[APB Slave Registers]
            DMA_FSM[DMA Control FSM]
            FIFO[Data Buffer / FIFO]
            DMA_M[AXI4 Master Core]
        end

        subgraph Interconnect["AXI Interconnect (axi_interconnect.v)"]
            XBAR[Address Router & Multiplexer]
        end

        subgraph Memory["AXI4 Slave (axi_full_slave.v)"]
            SLV_RAM[1024-word Dual-Ported RAM]
        end
    end

    APB_M -->|APB Bus: PSEL, PENABLE, PADDR, PWDATA| APB_IF
    DMA_FSM --> DMA_M
    DMA_M <-->|AXI4 5-Channel Bus| XBAR
    XBAR <-->|AXI4 Routed Bus| SLV_RAM
    DMA_FSM -->|Interrupt & Status| Host
```

---

## 3. Protocol Implementation Details

### 3.1 AXI4 Full 5-Channel Interface
AXI4 separates address and data channels into 5 independent unidirectional channels:

```mermaid
sequenceDiagram
    autonumber
    participant M as AXI4 Master (DMA)
    participant S as AXI4 Slave (Memory)

    Note over M,S: Write Transaction Flow
    M->>S: AW Channel (AWADDR, AWLEN, AWSIZE, AWBURST, AWVALID)
    S-->>M: AWREADY
    loop Each Data Beat (up to AWLEN + 1)
        M->>S: W Channel (WDATA, WSTRB, WLAST on final beat, WVALID)
        S-->>M: WREADY
    end
    S->>M: B Channel (BRESP, BVALID)
    M-->>S: BREADY

    Note over M,S: Read Transaction Flow
    M->>S: AR Channel (ARADDR, ARLEN, ARSIZE, ARBURST, ARVALID)
    S-->>M: ARREADY
    loop Each Data Beat (up to ARLEN + 1)
        S->>M: R Channel (RDATA, RRESP, RLAST on final beat, RVALID)
        M-->>S: RREADY
    end
```

- **Write Address Channel (`AW`)**: Provides `AWADDR`, `AWLEN` (0–15 for 1–16 beats), `AWSIZE`, `AWBURST` (`INCR`), and transaction IDs.
- **Write Data Channel (`W`)**: Streams data beats with byte strobes (`WSTRB[3:0]`) and flags the final beat with `WLAST`.
- **Write Response Channel (`B`)**: Confirms completion status (`BRESP = OKAY / SLVERR`).
- **Read Address Channel (`AR`)**: Sends starting address and length (`ARLEN`, `ARSIZE`, `ARBURST`).
- **Read Data Channel (`R`)**: Streams data from slave with `RLAST` assertion on the last beat and status (`RRESP`).

---

## 4. DMA Controller & Register Map

### 4.1 DMA Internal State Machine

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> CALC_CHUNK : Start Bit Asserted (CTRL[0])
    CALC_CHUNK --> READ_REQ : Remaining Bytes > 0
    READ_REQ --> READ_DATA : AR Handshake OK (ARVALID & ARREADY)
    READ_DATA --> WRITE_REQ : RLAST Received (FIFO filled)
    WRITE_REQ --> WRITE_DATA : AW Handshake OK (AWVALID & AWREADY)
    WRITE_DATA --> WRITE_RESP : WLAST Transferred
    WRITE_RESP --> CALC_CHUNK : BRESP == OKAY (Update Addrs & Decrement Beats)
    CALC_CHUNK --> DONE : Remaining Beats == 0
    DONE --> IDLE : Interrupt Cleared / Next Transfer
```

### 4.2 APB Configuration Registers

| Offset | Register Name | Description | Access |
| :---: | :--- | :--- | :---: |
| `0x00` | `CTRL` | Control: Bit 0 = Start transfer, Bit 1 = Soft Reset | R/W |
| `0x04` | `SRC_ADDR` | Starting source memory address | R/W |
| `0x08` | `DST_ADDR` | Starting destination memory address | R/W |
| `0x0C` | `TRANSFER_LEN` | Total transfer length in beats (1 to 256) | R/W |
| `0x10` | `BURST_CONFIG` | Configurable burst length (2, 4, 8, 16 beats) and beat transfer size | R/W |
| `0x14` | `STATUS` | Status: Bit 0 = Busy, Bit 1 = Done, Bit 2 = Error | R Only |

---

## 5. Simulation & Verification

### 5.1 Protocol Verification (`axi_full_tb.v`)
- Verifies 1-beat, 4-beat, 8-beat, and 16-beat `INCR` bursts.
- Checks `AWREADY`/`WREADY` handshakes, byte strobes (`WSTRB`), `WLAST`, and `RLAST` generation.
- Validates data integrity for read-after-write cycles across varying burst sizes.

#### Simulation Waveform: GTKWave Protocol Verification
![GTKWave AXI Protocol Waveform](axi_full_tb_waveform.png)

> **Waveform Observations:**
> - **AW Channel:** Handshake completes when `awvalid` and `awready` are both high at `awaddr = 0x00000010`.
> - **W Channel:** `wdata` streams `0xA1B2C3D4` with `wstrb = 0xF` and `wlast` pulsed high for single beat write.
> - **User Interface:** `user_start_write` pulses high to initiate, followed by clean completion with `user_write_done`.

---

### 5.2 System & DMA Integration Verification (`amba_system_tb.v`)
- **APB Register Configuration:** Configures Source Address (`0x00000000`), Destination Address (`0x00000100`), and Transfer Length.
- **Bulk Transfer Chunking:** Tests large (e.g. 64-beat) and unaligned (e.g. 23-beat) transfers automatically divided into compliant 16-beat and remainder sub-bursts.
- **End-to-End Data Integrity:** Checks that data stored in destination RAM matches source RAM and verifies that `interrupt` and `status_done` assert upon completion.

#### Simulation Waveform: DMA State & Transfer Execution
![DMA FSM Waveform](DMA_FSM_Waveform_Testbench.png)

---

## 6. Directory Structure

```text
AMBA_AXI/
├── amba_system_tb.v              # Top-level system DMA verification testbench
├── amba_system_top.v             # AMBA system top-level integration
├── axi_full_master.v             # Full AXI4 Master module
├── axi_full_slave.v              # Full AXI4 Slave RAM module
├── axi_full_tb.v                 # Protocol-level AXI4 testbench
├── axi_interconnect.v            # AXI crossbar / interconnect module
├── dma_controller.v              # DMA Controller (APB Slave + AXI Master)
├── DMA_FSM_Waveform_Testbench.png # DMA transfer simulation waveform
├── axi_full_tb_waveform.png      # GTKWave protocol waveform capture
└── README.md                     # Project documentation
```

---

## 7. How to Run Simulation

### Using Icarus Verilog (`iverilog`) & GTKWave

```bash
# 1. Simulate AXI4 Protocol Testbench
iverilog -o axi_full_tb.vvp axi_full_tb.v axi_full_master.v axi_full_slave.v
vvp axi_full_tb.vvp
gtkwave axi_full_tb.vcd

# 2. Simulate AMBA System & DMA Testbench
iverilog -o amba_system_tb.vvp amba_system_tb.v amba_system_top.v dma_controller.v axi_interconnect.v axi_full_master.v axi_full_slave.v
vvp amba_system_tb.vvp
gtkwave amba_system_tb.vcd
```

