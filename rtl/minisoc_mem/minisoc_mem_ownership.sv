/*
 * MiniSoC AES - Semana 7
 * Ownership da memoria single-port (Block Guide, secoes 7.2 e 7.3).
 *
 * Contrato de integracao:
 * - clk_i always-on; mem_sel_aes_i e sys_clk_available_i no dominio clk_i.
 * - O mestre externo encerra os acessos e mantem mem_clk_i baixo durante
 *   a troca; so retoma depois da devolucao. Nao ha ready externo no guia.
 *   Esta e uma restricao adicional proposta, nao definida no Block Guide.
 *   A latencia da devolucao apos a escrita SPI deve ser verificada no top.
 *   Clock externo parado alto impede o fechamento ate retornar a zero.
 * - mem_clk_i deve estar baixo ao menos uma vez durante reset ou antes
 *   da primeira borda valida, para inicializar o latch de clock externo.
 * - Top-level impede devolucao com AES ocupado e mantem sys_clk_i ativo
 *   ate concluir a concessao/devolucao em andamento.
 * - Reset global aborta operacoes em andamento; SRAM nao e resetada.
 *   Nao ha garantia de largura de pulso durante reset; antes de retomar
 *   acessos, manter clocks em condicao segura e respeitar recovery/removal.
 * - Gating/mux, CDC/RDC e timing fisico precisam de validacao. Em especial,
 *   o pedido do gate externo deve estabilizar antes da retomada de mem_clk.
 */
module minisoc_mem_ownership (
    input  logic        clk_i,
    input  logic        rst_n_i,
    input  logic        mem_sel_aes_i,
    input  logic        sys_clk_available_i,
    output logic        aes_grant_o,
    output logic        ext_grant_o,
    output logic        ownership_busy_o,
    input  logic        mem_clk_i,
    input  logic [9:0]  ext_addr_i,
    input  logic [31:0] ext_wdata_i,
    input  logic        ext_wr_en_i,
    output logic [31:0] ext_rdata_o,
    input  logic        sys_clk_i,
    input  logic [9:0]  aes_addr_i,
    input  logic [31:0] aes_wdata_i,
    input  logic        aes_wr_en_i,
    output logic [31:0] aes_rdata_o
);

    // 1. Estados e sinais de controle registrados no always-on.
    typedef enum logic [2:0] {
        ST_EXTERNAL,
        ST_CLOSE_EXT,
        ST_OPEN_AES,
        ST_AES,
        ST_CLOSE_AES,
        ST_OPEN_EXT
    } owner_state_t;
    owner_state_t state_q;
    logic ext_enable_req_q, aes_enable_req_q;
    logic route_aes_q;

    // 2. Resets de controle (nao resetam a memoria).
    (* ASYNC_REG = "TRUE" *) logic [1:0] ref_rst_sync_q;
    (* ASYNC_REG = "TRUE" *) logic [1:0] aes_rst_sync_q;
    logic ref_rst_n, aes_rst_n;

    always_ff @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) ref_rst_sync_q <= '0;
        else          ref_rst_sync_q <= {ref_rst_sync_q[0], 1'b1};
    end
    always_ff @(posedge sys_clk_i or negedge rst_n_i) begin
        if (!rst_n_i) aes_rst_sync_q <= '0;
        else          aes_rst_sync_q <= {aes_rst_sync_q[0], 1'b1};
    end
    assign ref_rst_n = ref_rst_sync_q[1];
    assign aes_rst_n = aes_rst_sync_q[1];

    // 3. Gate externo. O latch e transparente com mem_clk baixo.
    // Nao precisa de bordas preparatorias nem de sys_clk para abrir.
    // Durante reset, a selecao default e externa; escrita e bloqueada.
    // Sem reset assincrono no latch: nao abre/trunca pulso alto por si so.
    logic ext_gate_q;
    logic ram_ext_clk;
    always_latch begin
        if (!mem_clk_i)
            ext_gate_q <= !rst_n_i || !ref_rst_n || ext_enable_req_q;
    end
    assign ram_ext_clk = mem_clk_i & ext_gate_q;

    // 4. Gate AES: sincroniza pedido e muda enable na borda de descida.
    (* ASYNC_REG = "TRUE" *) logic [1:0] aes_enable_sync_q;
    logic aes_gate_q;
    logic ram_aes_clk;
    always_ff @(posedge sys_clk_i or negedge aes_rst_n) begin
        if (!aes_rst_n) aes_enable_sync_q <= '0;
        else aes_enable_sync_q <= {aes_enable_sync_q[0], aes_enable_req_q};
    end
    always_ff @(negedge sys_clk_i or negedge aes_rst_n) begin
        if (!aes_rst_n) aes_gate_q <= 1'b0;
        else            aes_gate_q <= aes_enable_sync_q[1];
    end
    assign ram_aes_clk = sys_clk_i & aes_gate_q;

    // 5. Confirmacoes de enable no dominio always-on.
    (* ASYNC_REG = "TRUE" *) logic [1:0] ext_gate_sync_q;
    (* ASYNC_REG = "TRUE" *) logic [1:0] aes_gate_sync_q;
    always_ff @(posedge clk_i or negedge ref_rst_n) begin
        if (!ref_rst_n) begin
            // Rota externa default. O contrato de reset garante gate aberto
            // antes da primeira borda externa valida.
            ext_gate_sync_q <= 2'b11;
            aes_gate_sync_q <= 2'b00;
        end else begin
            ext_gate_sync_q <= {ext_gate_sync_q[0], ext_gate_q};
            aes_gate_sync_q <= {aes_gate_sync_q[0], aes_gate_q};
        end
    end

    // 6. FSM break-before-make.
    // A rota muda somente apos confirmar que o clock anterior foi fechado.
    // Nenhum pedido novo e enviado ao AES sem clock disponivel.
    // Uma vez emitido um pedido de abertura AES, aguarda seu ACK antes
    // de solicitar o fechamento, mesmo se o usuario cancelar a reserva.
    always_ff @(posedge clk_i or negedge ref_rst_n) begin
        if (!ref_rst_n) begin
            state_q          <= ST_EXTERNAL;
            route_aes_q      <= 1'b0;
            ext_enable_req_q <= 1'b1;
            aes_enable_req_q <= 1'b0;
        end else begin
            case (state_q)
                ST_EXTERNAL: begin
                    if (mem_sel_aes_i) begin
                        ext_enable_req_q <= 1'b0;
                        state_q          <= ST_CLOSE_EXT;
                    end
                end

                ST_CLOSE_EXT: begin
                    if (!ext_gate_sync_q[1]) begin
                        if (!mem_sel_aes_i) begin
                            // Cancelamento sem depender de sys_clk.
                            ext_enable_req_q <= 1'b1;
                            state_q          <= ST_OPEN_EXT;
                        end else if (sys_clk_available_i) begin
                            route_aes_q      <= 1'b1;
                            aes_enable_req_q <= 1'b1;
                            state_q          <= ST_OPEN_AES;
                        end
                    end
                end

                ST_OPEN_AES: begin
                    if (aes_gate_sync_q[1]) begin
                        if (mem_sel_aes_i) begin
                            state_q <= ST_AES;
                        end else begin
                            aes_enable_req_q <= 1'b0;
                            state_q          <= ST_CLOSE_AES;
                        end
                    end
                end

                ST_AES: begin
                    if (!mem_sel_aes_i) begin
                        aes_enable_req_q <= 1'b0;
                        state_q          <= ST_CLOSE_AES;
                    end
                end

                ST_CLOSE_AES: begin
                    if (!aes_gate_sync_q[1]) begin
                        route_aes_q      <= 1'b0;
                        ext_enable_req_q <= 1'b1;
                        state_q          <= ST_OPEN_EXT;
                    end
                end

                ST_OPEN_EXT: begin
                    if (ext_gate_sync_q[1])
                        state_q <= ST_EXTERNAL;
                end

                default: begin
                    // Estado ilegal: bloqueia os pedidos; recuperacao via
                    // reset global. Nao muda mux enquanto clock pode estar alto.
                    ext_enable_req_q <= 1'b0;
                    aes_enable_req_q <= 1'b0;
                end
            endcase
        end
    end

    // 7. Concessoes. A concessao AES e local ao sys_clk e a externa
    //    e confirmada no always-on. O top-level usa ownership_busy_o
    //    para autorizar dispatch e desligamento do PLL.
    assign aes_grant_o = aes_rst_n && aes_gate_q;
    assign ext_grant_o = ref_rst_n && (state_q == ST_EXTERNAL) &&
                         ext_gate_sync_q[1];
    assign ownership_busy_o = !ref_rst_n || !(
        (ext_grant_o && !mem_sel_aes_i) ||
        ((state_q == ST_AES) && mem_sel_aes_i && aes_gate_sync_q[1])
    );

    // 8. Memoria original da Semana 6. Sem captura de endereco/dados
    //    no always-on e sem clock sintetizado a partir de clk_i.
    //    Cada borda externa autorizada acessa a SRAM na propria borda.
    minisoc_memory u_memory (
        .mem_sel_aes_i (route_aes_q),
        .mem_clk_i     (ram_ext_clk),
        .ext_addr_i    (ext_addr_i),
        .ext_wdata_i   (ext_wdata_i),
        .ext_wr_en_i   (ext_wr_en_i && rst_n_i),
        .ext_rdata_o   (ext_rdata_o),
        .sys_clk_i     (ram_aes_clk),
        .aes_addr_i    (aes_addr_i),
        .aes_wdata_i   (aes_wdata_i),
        .aes_wr_en_i   (aes_wr_en_i && aes_grant_o && rst_n_i),
        .aes_rdata_o   (aes_rdata_o)
    );
endmodule
