
/*
 * Projeto: MiniSoC AES
 * Modulo: minisoc_cdc_cmd
 *
 * Semana 7 - Integracao do MiniSoC.
 *
 * Responsavel pela transferencia do comando START
 * e dos dados de configuracao entre os dominios
 * always-on e sys_clk.
 *
 * Estrategia:
 * - Handshake baseado em toggle;
 * - Sincronizadores de dois flip-flops;
 * - Transferencia de dados por bundled-data;
 * - Assercao assincrona e liberacao sincrona do reset.
 */

module minisoc_cdc_cmd #(

    parameter int DATA_WIDTH = 356

)(

    // Clocks e reset global.
    input  logic                  src_clk_i,
    input  logic                  dst_clk_i,
    input  logic                  rst_n_i,

    // Interface de origem (always-on).
    input  logic                  src_start_i,
    input  logic [DATA_WIDTH-1:0] src_data_i,
    output logic                  src_ready_o,

    // Interface de destino (AES Engine).
    input  logic                  dst_ready_i,
    output logic                  dst_start_o,
    output logic [DATA_WIDTH-1:0] dst_data_o

);

    // =====================================================
    // 1. SINAIS INTERNOS
    // =====================================================

    // Sincronizacao da liberacao do reset.
    logic [1:0] src_rst_sync_q;
    logic [1:0] dst_rst_sync_q;

    // Resets internos de cada dominio.
    logic src_rst_n;
    logic dst_rst_n;

    // Buffers de configuracao.
    logic [DATA_WIDTH-1:0] src_data_q;
    logic [DATA_WIDTH-1:0] dst_data_q;

    // Requisicao CDC (origem -> destino).
    logic req_toggle_q;
    logic req_meta_q;
    logic req_sync_q;

    // Confirmacao CDC (destino -> origem).
    logic ack_toggle_q;
    logic ack_meta_q;
    logic ack_sync_q;

    // Indicacao de comando armazenado no destino.
    logic cmd_loaded_q;


    // =====================================================
    // 2. SINCRONIZACAO DO RESET
    // =====================================================

    // Dominio de origem (always-on).
    // Assercao assincrona e liberacao sincrona.

    always_ff @(posedge src_clk_i or negedge rst_n_i) begin

        if (!rst_n_i) begin

            src_rst_sync_q <= 2'b00;

        end
        else begin

            src_rst_sync_q <= {src_rst_sync_q[0], 1'b1};

        end
    end

    // Dominio de destino (AES Engine).
    // Assercao assincrona e liberacao sincrona.

    always_ff @(posedge dst_clk_i or negedge rst_n_i) begin

        if (!rst_n_i) begin

            dst_rst_sync_q <= 2'b00;

        end
        else begin

            dst_rst_sync_q <= {dst_rst_sync_q[0], 1'b1};

        end
    end

    // Geracao dos resets internos sincronizados.
    assign src_rst_n = src_rst_sync_q[1];
    assign dst_rst_n = dst_rst_sync_q[1];


    // =====================================================
    // 3. SINAIS DE CONTROLE DO HANDSHAKE
    // =====================================================

    // Origem disponivel quando nao existe
    // uma requisicao pendente.
    assign src_ready_o =
        src_rst_n &&
        (req_toggle_q == ack_sync_q);

    // Entrega do START somente quando a configuracao
    // estiver armazenada e o destino estiver disponivel.
    assign dst_start_o =
        dst_rst_n &&
        cmd_loaded_q &&
        dst_ready_i;

    // Disponibilizacao da configuracao no destino.
    assign dst_data_o = dst_data_q;


    // =====================================================
    // 4. CAPTURA DO COMANDO NA ORIGEM
    // =====================================================

    always_ff @(posedge src_clk_i or negedge src_rst_n) begin

        if (!src_rst_n) begin

            src_data_q   <= '0;
            req_toggle_q <= 1'b0;

        end
        else if (src_start_i && src_ready_o) begin

            // Armazenamento da configuracao associada
            // ao comando START (snapshot).
            src_data_q <= src_data_i;

            // Publicacao de uma nova requisicao CDC.
            req_toggle_q <= ~req_toggle_q;

        end
    end


    // =====================================================
    // 5. SINCRONIZACAO DA REQUISICAO CDC
    // =====================================================

    // Sincronizador de dois flip-flops para transferencia
    // da requisicao entre os dominios de clock.

    always_ff @(posedge dst_clk_i or negedge dst_rst_n) begin

        if (!dst_rst_n) begin

            req_meta_q <= 1'b0;
            req_sync_q <= 1'b0;

        end
        else begin

            req_meta_q <= req_toggle_q;
            req_sync_q <= req_meta_q;

        end
    end


    // =====================================================
    // 6. CAPTURA E ENTREGA DO COMANDO NO DESTINO
    // =====================================================

    always_ff @(posedge dst_clk_i or negedge dst_rst_n) begin

        if (!dst_rst_n) begin

            dst_data_q   <= '0;
            cmd_loaded_q <= 1'b0;
            ack_toggle_q <= 1'b0;

        end
        else begin

            // Comando ja armazenado no destino.
            if (cmd_loaded_q) begin

                // Entrega somente quando o destino
                // estiver disponivel.
                if (dst_ready_i) begin

                    cmd_loaded_q <= 1'b0;

                    // Confirmacao da entrega do comando.
                    ack_toggle_q <= req_sync_q;

                end
            end

            // Identificacao de uma nova requisicao.
            else if (req_sync_q != ack_toggle_q) begin

                // Captura do barramento de configuracao
                // mantido estavel na origem.
                dst_data_q <= src_data_q;

                // Indica que existe um comando pronto
                // para ser entregue ao destino.
                cmd_loaded_q <= 1'b1;

            end

        end
    end


    // =====================================================
    // 7. SINCRONIZACAO DA CONFIRMACAO CDC
    // =====================================================

    // Sincronizador de dois flip-flops para transferencia
    // da confirmacao do destino para a origem.

    always_ff @(posedge src_clk_i or negedge src_rst_n) begin

        if (!src_rst_n) begin

            ack_meta_q <= 1'b0;
            ack_sync_q <= 1'b0;

        end
        else begin

            ack_meta_q <= ack_toggle_q;
            ack_sync_q <= ack_meta_q;

        end
    end

endmodule
