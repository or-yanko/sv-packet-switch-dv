        await FallingEdge(
            dut.clk
        )  # wait clock goes down (make sure clk state is down in the beggining of each test cycle)

        # ==== inject input ====
        for i in range(n):
            indx = (ptr + i) % n
            if (req >> indx) & 1:
        ptr = next_ptr
        await RisingEdge(dut.clk)  # wait for the clock goes up
