@IsTest
private class ReportesImplementacionesControllerTest {

    static final String CUENTA = 'Cuenta Reportes Prueba';
    static final String PATITO = 'Patito Reportes Sa de CV';

    static String primerValor(Schema.DescribeFieldResult campo, Integer saltar) {
        Integer visto = 0;
        for (Schema.PicklistEntry p : campo.getPicklistValues()) {
            if (!p.isActive()) continue;
            if (visto == saltar) return p.getValue();
            visto++;
        }
        return null;
    }

    static Delivery_y_Desarrollo__c registro(String tipo, Id cuenta, Id oportunidad) {
        return new Delivery_y_Desarrollo__c(Name = 'Registro ' + tipo, Tipo_de_Ejecucion__c = tipo,
            Etapa_del_Proyecto__c = 'Kick Off', Oportunidad__c = oportunidad, Cuenta_Comercial__c = cuenta);
    }

    /*
     * El reporte filtra por fecha de finalización (Fecha_Fin_de_Implementaci_n__c); la creación solo identifica el registro.
     * A  Implementación 10-jul-2026 (termina 12-jul), con acta enviada, responsable, asociados y satisfacción
     * B  Implementación creada 1-oct-2026 GMT, termina 30-sep: entra al Q3 (un registro creado antes o después del rango sí sale si termina dentro)
     * C  Implementación termina 1-oct-2026: queda fuera del Q3
     * D  Proyecto 15-ago-2026 (termina 20-ago)
     * E  Implementación de la cuenta de pruebas 1-ago-2026 (termina 5-ago)
     * F  Implementación sin fecha de finalización: no sale en el reporte
     */
    @TestSetup
    static void preparar() {
        Account cuenta = new Account(Name = CUENTA);
        Account patito = new Account(Name = PATITO);
        insert new List<Account>{ cuenta, patito };
        Opportunity oportunidad = new Opportunity(Name = 'Oportunidad Reportes Prueba', AccountId = cuenta.Id, StageName = 'Demostrar valor',
            LeadSource = 'Outbound (push)', CloseDate = Date.today().addDays(30));
        insert oportunidad;

        Delivery_y_Desarrollo__c a = registro('Implementación', cuenta.Id, oportunidad.Id);
        a.Soluci_n_adquirida__c = 'Evaluatest';
        a.Fecha_Envio_Acta_Entrega__c = Date.newInstance(2026, 9, 1);
        a.Fecha_Acordada_Final_Config__c = Date.newInstance(2026, 9, 15);
        a.Acta_de_Entrega_Firmada_Cliente__c = true;
        a.Total_Participantes__c = 12;
        a.Responsable_de_la_Implementaci_n__c = primerValor(Delivery_y_Desarrollo__c.Responsable_de_la_Implementaci_n__c.getDescribe(), 0);
        String primero = primerValor(Delivery_y_Desarrollo__c.Consultor_Asociado__c.getDescribe(), 0);
        String segundo = primerValor(Delivery_y_Desarrollo__c.Consultor_Asociado__c.getDescribe(), 1);
        a.Consultor_Asociado__c = segundo == null ? primero : primero + ';' + segundo;
        Delivery_y_Desarrollo__c b = registro('Implementación', cuenta.Id, oportunidad.Id);
        b.Etapa_del_Proyecto__c = 'No iniciada';
        b.Soluci_n_adquirida__c = 'Entorno+';
        Delivery_y_Desarrollo__c c = registro('Implementación', cuenta.Id, oportunidad.Id);
        Delivery_y_Desarrollo__c d = registro('Proyecto', cuenta.Id, oportunidad.Id);
        Delivery_y_Desarrollo__c e = registro('Implementación', patito.Id, oportunidad.Id);
        Delivery_y_Desarrollo__c f = registro('Implementación', cuenta.Id, oportunidad.Id);
        a.Fecha_Fin_de_Implementaci_n__c = Date.newInstance(2026, 7, 12);
        b.Fecha_Fin_de_Implementaci_n__c = Date.newInstance(2026, 9, 30);
        c.Fecha_Fin_de_Implementaci_n__c = Date.newInstance(2026, 10, 1);
        d.Fecha_Fin_de_Implementaci_n__c = Date.newInstance(2026, 8, 20);
        e.Fecha_Fin_de_Implementaci_n__c = Date.newInstance(2026, 8, 5);
        insert new List<Delivery_y_Desarrollo__c>{ a, b, c, d, e, f };

        Test.setCreatedDate(a.Id, Datetime.newInstanceGmt(2026, 7, 10, 18, 0, 0));
        Test.setCreatedDate(b.Id, Datetime.newInstanceGmt(2026, 10, 1, 5, 30, 0));
        Test.setCreatedDate(c.Id, Datetime.newInstanceGmt(2026, 10, 1, 6, 30, 0));
        Test.setCreatedDate(d.Id, Datetime.newInstanceGmt(2026, 8, 15, 18, 0, 0));
        Test.setCreatedDate(e.Id, Datetime.newInstanceGmt(2026, 8, 1, 18, 0, 0));
        Test.setCreatedDate(f.Id, Datetime.newInstanceGmt(2026, 8, 2, 18, 0, 0));
    }

    // los flows de la org renombran los registros: se identifican por cuenta, tipo y fecha de creación
    static String id15(String cuenta, String tipo, Datetime creado) {
        List<Delivery_y_Desarrollo__c> r = [
            SELECT Id FROM Delivery_y_Desarrollo__c
            WHERE Cuenta_Comercial__r.Name = :cuenta AND Tipo_de_Ejecucion__c = :tipo AND CreatedDate = :creado
        ];
        System.assertEquals(1, r.size(), 'datos de prueba: ' + cuenta + ' ' + tipo + ' ' + creado);
        return String.valueOf(r[0].Id).left(15);
    }

    static ReportesImplementacionesController.Filtros q3() {
        ReportesImplementacionesController.Filtros f = new ReportesImplementacionesController.Filtros();
        f.desde = '2026-07-01';
        f.hasta = '2026-09-30';
        return f;
    }

    static List<String> ids(ReportesImplementacionesController.Hoja hoja) {
        List<String> salida = new List<String>();
        for (List<Object> fila : hoja.filas) salida.add((String) fila[0]);
        return salida;
    }

    static List<String> encabezados(ReportesImplementacionesController.Hoja hoja) {
        List<String> salida = new List<String>();
        for (ReportesImplementacionesController.Columna c : hoja.columnas) salida.add(c.encabezado);
        return salida;
    }

    static Integer columna(ReportesImplementacionesController.Hoja hoja, String encabezado) {
        List<String> e = encabezados(hoja);
        System.assert(e.contains(encabezado), 'falta la columna ' + encabezado);
        return e.indexOf(encabezado);
    }

    @IsTest
    static void implementaciones_trae_una_hoja_con_los_encabezados_de_la_especificacion() {
        ReportesImplementacionesController.Reporte r = ReportesImplementacionesController.getReporteImplementaciones(q3());
        System.assertEquals('Reporte_implementaciones_2026-07-01_a_2026-09-30.xlsx', r.archivo);
        System.assertEquals(6, r.hojas.size(), 'A&S, DO, Otras y sus encuestas');
        System.assertEquals('A&S', r.hojas[0].nombre);
        System.assertEquals('DO', r.hojas[1].nombre);

        List<String> principal = encabezados(principal(r));
        System.assertEquals(22, principal.size());
        System.assertEquals('Implementación: Id.', principal[0]);
        System.assertEquals('Responsable de la Implementación', principal[4], 'los datos de identificación van primero');
        System.assertEquals('Etapa del Proyecto/Implementacion', principal[6]);
        System.assertEquals('Implementación: Fecha de creación', principal[7]);
        System.assertEquals('Fecha Inicio Implementación', principal[8]);
        System.assertEquals('Fecha estimada fin implementación/proyecto', principal[9], 'después de la fecha de inicio');
        System.assertEquals('Fecha fin', principal[10]);
        System.assertEquals('Fecha Sesión Final Cliente', principal[11]);
        System.assertEquals('Encuesta de Satisfacción Enviada', principal[19]);
        System.assertEquals('Comentarios Sesión final', principal[21]);
        // la fecha fin del registro A (Fecha_Fin_de_Implementaci_n__c = 12-jul-2026) sale en su fila
        System.assertEquals('2026-07-12', principal(r).filas[0][10]);

    }

    @IsTest
    static void implementaciones_respeta_el_rango_de_fecha_de_finalizacion_y_el_orden() {
        ReportesImplementacionesController.Reporte r = ReportesImplementacionesController.getReporteImplementaciones(q3());
        String a = id15(CUENTA, 'Implementación', Datetime.newInstanceGmt(2026, 7, 10, 18, 0, 0));
        String b = id15(CUENTA, 'Implementación', Datetime.newInstanceGmt(2026, 10, 1, 5, 30, 0));
        System.assertEquals(new List<String>{ a, b }, ids(principal(r)), 'A y B, por fecha de finalización ascendente; sin C (termina 1-oct), F (sin fecha de fin), proyecto ni pruebas');
        System.assertEquals(2, r.registros);
        System.assertEquals(false, r.hayMas);
        System.assertEquals(15, a.length());

        Integer creacion = columna(principal(r), 'Implementación: Fecha de creación');
        System.assertEquals('2026-07-10', principal(r).filas[0][creacion]);
        System.assertEquals('2026-09-30', principal(r).filas[1][creacion], 'la fecha de creación se muestra en hora de México, no en GMT');
        // el rango no mira la creación: A (creada en julio) sale en un rango que solo contiene su fecha de fin
        ReportesImplementacionesController.Filtros solo = new ReportesImplementacionesController.Filtros();
        solo.desde = '2026-07-12';
        solo.hasta = '2026-07-12';
        System.assertEquals(new List<String>{ a }, ids(principal(ReportesImplementacionesController.getReporteImplementaciones(solo))));
    }

    @IsTest
    static void convierte_booleanos_numeros_fechas_y_multiseleccion() {
        ReportesImplementacionesController.Hoja h = principal(ReportesImplementacionesController.getReporteImplementaciones(q3()));
        List<Object> fila = h.filas[0];
        System.assertEquals('Sí', fila[columna(h, 'Acta de entrega firmada cliente')]);
        System.assertEquals('No', h.filas[1][columna(h, 'Acta de entrega firmada cliente')]);
        System.assertEquals('', fila[columna(h, 'Satisfacion del Cliente')], 'la satisfacción la calcula el sistema con las encuestas: sin encuestas sale vacía');
        System.assertEquals('2026-09-15', fila[columna(h, 'Fecha estimada fin implementación/proyecto')]);
        System.assertEquals('', fila[columna(h, 'Fecha Recibo VoBo Cliente')], 'una fecha vacía sale como texto vacío, no null');
        for (List<Object> f : h.filas) {
            for (Object celda : f) System.assertNotEquals(null, celda, 'Aura descarta los null de una lista y desplaza las columnas');
            System.assertEquals(h.columnas.size(), f.size());
        }
        String asociados = (String) fila[columna(h, 'Consultor Asociado')];
        System.assert(!asociados.contains(';') || asociados.contains('; '), 'los valores de multiselección se unen con "; "');
        System.assertNotEquals(null, fila[columna(h, 'Responsable de la Implementación')]);
    }

    @IsTest
    static void la_hoja_de_encuestas_lista_cada_encuesta_con_su_estado_calificacion_y_promedio() {
        Delivery_y_Desarrollo__c a = [SELECT Id FROM Delivery_y_Desarrollo__c WHERE CreatedDate = :Datetime.newInstanceGmt(2026, 7, 10, 18, 0, 0)];
        Delivery_y_Desarrollo__c proyecto = [SELECT Id FROM Delivery_y_Desarrollo__c WHERE CreatedDate = :Datetime.newInstanceGmt(2026, 8, 15, 18, 0, 0)];
        insert new List<Encuesta__c>{
            new Encuesta__c(Implementacion__c = a.Id, Definicion__c = 'Satisfacción Implementación', Especialista__c = 'Tania', Estatus__c = 'Contestada',
                Puntaje__c = 9, Fecha_Envio__c = Datetime.newInstanceGmt(2026, 7, 13, 18, 0, 0), Fecha_Respuesta__c = Datetime.newInstanceGmt(2026, 7, 14, 18, 0, 0)),
            new Encuesta__c(Implementacion__c = a.Id, Definicion__c = 'Satisfacción Implementación', Estatus__c = 'Contestada', Puntaje__c = 7),
            new Encuesta__c(Implementacion__c = a.Id, Definicion__c = 'Satisfacción Implementación', Estatus__c = 'Enviada'),
            new Encuesta__c(Implementacion__c = a.Id, Definicion__c = 'Satisfacción Implementación', Estatus__c = 'Reemplazada'),
            new Encuesta__c(Implementacion__c = proyecto.Id, Definicion__c = 'Satisfacción Proyecto', Estatus__c = 'Pendiente')
        };
        ReportesImplementacionesController.Hoja h = encuestas(ReportesImplementacionesController.getReporteImplementaciones(q3()));
        System.assertEquals('Encuestas A&S', h.nombre);
        System.assertEquals(4, h.filas.size(), 'solo las de las implementaciones del reporte');
        Integer promedio = columna(h, 'Promedio de calificación');
        Integer nContestadas = 0;
        Integer nNo = 0;
        for (List<Object> fila : h.filas) {
            System.assertEquals(fila[columna(h, 'Responsable de la Implementación')], fila[columna(h, 'Especialista')], 'el especialista sale del registro, no de la copia de la encuesta');
            System.assertEquals(h.columnas.size(), fila.size());
            for (Object celda : fila) System.assertNotEquals(null, celda);
            System.assertEquals(8, fila[promedio], 'promedio de las dos contestadas (9 y 7)');
            System.assertEquals(String.valueOf(a.Id).left(15), fila[columna(h, 'ID Implementación')]);
            String estado = (String) fila[columna(h, 'Estado de la encuesta')];
            if (estado == 'Contestada') nContestadas++;
            if (estado == 'No contestada') { nNo++; System.assertEquals('', fila[columna(h, 'Calificación')]); }
        }
        System.assertEquals(2, nContestadas);
        System.assertEquals(1, nNo);
        // el proyecto sale en el reporte de proyectos, como No contestada y sin promedio
        ReportesImplementacionesController.Hoja hp = encuestas(ReportesImplementacionesController.getReporteProyectos(q3()));
        System.assertEquals(1, hp.filas.size());
        System.assertEquals('No contestada', hp.filas[0][columna(hp, 'Estado de la encuesta')]);
        System.assertEquals('', hp.filas[0][columna(hp, 'Promedio de calificación')]);
        System.assertEquals('No contestada', ReportesImplementacionesController.estadoEncuesta('Expirada'));
    }

    @IsTest
    static void la_hoja_de_encuestas_junta_los_toques_de_cada_persona_en_orden() {
        Delivery_y_Desarrollo__c a = [SELECT Id FROM Delivery_y_Desarrollo__c WHERE CreatedDate = :Datetime.newInstanceGmt(2026, 7, 10, 18, 0, 0)];
        List<Encuesta__c> encuestas = new List<Encuesta__c>();
        // se insertan intercalados, como los crea el envío diario: contacto y adicional, toque 1 y luego los siguientes
        for (String dato : new List<String>{ 'c|1|Reemplazada', 'x|1|Reemplazada', 'c|2|Reemplazada', 'x|2|Contestada', 'c|3|Contestada' }) {
            List<String> p = dato.split('\\|');
            encuestas.add(new Encuesta__c(Implementacion__c = a.Id, Definicion__c = 'Satisfacción Implementación', Es_Adicional__c = p[0] == 'x',
                Correo_Destinatario__c = p[0] + '@example.com', Numero_Toque__c = Integer.valueOf(p[1]), Estatus__c = p[2]));
        }
        insert encuestas;
        ReportesImplementacionesController.Hoja h = encuestas(ReportesImplementacionesController.getReporteImplementaciones(q3()));
        List<String> filas = new List<String>();
        for (List<Object> f : h.filas) {
            filas.add(String.valueOf(f[columna(h, 'Destinatario')]).left(1) + '|' + f[columna(h, 'Toque')] + '|' + f[columna(h, 'Estado de la encuesta')]);
        }
        System.assertEquals(new List<String>{ 'c|1|Reemplazada', 'c|2|Reemplazada', 'c|3|Contestada', 'x|1|Reemplazada', 'x|2|Contestada' }, filas);
    }

    @IsTest
    static void proyectos_trae_solo_proyectos_en_una_hoja() {
        ReportesImplementacionesController.Reporte r = ReportesImplementacionesController.getReporteProyectos(q3());
        System.assertEquals('Reporte_proyectos_2026-07-01_a_2026-09-30.xlsx', r.archivo);
        System.assertEquals(6, r.hojas.size(), 'A&S, DO, Otras y sus encuestas');
        System.assertEquals('A&S', r.hojas[0].nombre);
        List<String> e = encabezados(principal(r));
        System.assertEquals(22, e.size());
        System.assertEquals('Fecha estimada fin implementación/proyecto', e[9]);
        System.assertEquals('Fecha fin', e[10]);
        System.assertEquals('Encuesta de Satisfacción enviada', e[19]);
        System.assertEquals(new List<String>{ id15(CUENTA, 'Proyecto', Datetime.newInstanceGmt(2026, 8, 15, 18, 0, 0)) }, ids(principal(r)));
    }

    @IsTest
    static void la_cuenta_de_pruebas_solo_entra_si_el_panel_la_muestra() {
        ReportesImplementacionesController.Filtros f = q3();
        System.assertEquals(2, principal(ReportesImplementacionesController.getReporteImplementaciones(f)).filas.size());
        f.incluirPruebas = true;
        List<String> con = ids(principal(ReportesImplementacionesController.getReporteImplementaciones(f)));
        System.assertEquals(3, con.size());
        System.assert(con.contains(id15(PATITO, 'Implementación', Datetime.newInstanceGmt(2026, 8, 1, 18, 0, 0))));
    }

    @IsTest
    static void aplica_los_filtros_del_panel() {
        String a = id15(CUENTA, 'Implementación', Datetime.newInstanceGmt(2026, 7, 10, 18, 0, 0));
        String b = id15(CUENTA, 'Implementación', Datetime.newInstanceGmt(2026, 10, 1, 5, 30, 0));

        ReportesImplementacionesController.Filtros f = q3();
        f.etapa = 'noIniciada';
        System.assertEquals(new List<String>{ b }, ids(principal(ReportesImplementacionesController.getReporteImplementaciones(f))));

        f = q3();
        f.etapa = 'kickoff';
        System.assertEquals(new List<String>{ a }, ids(principal(ReportesImplementacionesController.getReporteImplementaciones(f))));

        f = q3();
        f.cuenta = CUENTA;
        System.assertEquals(2, principal(ReportesImplementacionesController.getReporteImplementaciones(f)).filas.size());
        f.cuenta = 'Otra cuenta';
        System.assertEquals(0, principal(ReportesImplementacionesController.getReporteImplementaciones(f)).filas.size());

        f = q3();
        f.solucion = 'Evaluatest';
        System.assertEquals(new List<String>{ a }, ids(principal(ReportesImplementacionesController.getReporteImplementaciones(f))));

        f = q3();
        f.responsable = ReportesImplementacionesController.SIN_RESPONSABLE;
        System.assertEquals(new List<String>{ b }, ids(principal(ReportesImplementacionesController.getReporteImplementaciones(f))));
        f.responsable = primerValor(Delivery_y_Desarrollo__c.Responsable_de_la_Implementaci_n__c.getDescribe(), 0);
        System.assertEquals(new List<String>{ a }, ids(principal(ReportesImplementacionesController.getReporteImplementaciones(f))));

        f = q3();
        f.asociado = primerValor(Delivery_y_Desarrollo__c.Consultor_Asociado__c.getDescribe(), 0);
        // los flows de la org pueden asignar consultores a otros registros: basta con que el filtro incluya al que lo tiene
        System.assert(ids(principal(ReportesImplementacionesController.getReporteImplementaciones(f))).contains(a));
        f.asociado = 'Consultor que no existe';
        System.assertEquals(0, principal(ReportesImplementacionesController.getReporteImplementaciones(f)).filas.size());

        f = q3();
        f.ids = new List<String>{ a, 'no es un id' };
        System.assertEquals(new List<String>{ a }, ids(principal(ReportesImplementacionesController.getReporteImplementaciones(f))), 'los Ids de 15 caracteres también sirven');
        f.ids = new List<String>();
        System.assertEquals(0, principal(ReportesImplementacionesController.getReporteImplementaciones(f)).filas.size(), 'una lista vacía no deja pasar nada');
    }

    @IsTest
    static void el_mes_del_panel_se_vuelve_rango_de_finalizacion() {
        ReportesImplementacionesController.Filtros f = new ReportesImplementacionesController.Filtros();
        f.mes = '2026-07';
        ReportesImplementacionesController.Reporte r = ReportesImplementacionesController.getReporteImplementaciones(f);
        System.assertEquals('Reporte_implementaciones_2026-07-01_a_2026-07-31.xlsx', r.archivo);
        System.assertEquals(1, principal(r).filas.size());
        // con rango dentro del mes, manda la intersección
        f.desde = '2026-07-15';
        System.assertEquals('Reporte_implementaciones_2026-07-15_a_2026-07-31.xlsx', ReportesImplementacionesController.getReporteImplementaciones(f).archivo);
    }

    @IsTest
    static void pagina_por_cursor_sin_perder_ni_repetir_filas() {
        ReportesImplementacionesController.tamanoPagina = 1;
        ReportesImplementacionesController.Filtros f = q3();
        ReportesImplementacionesController.Reporte primera = ReportesImplementacionesController.getReporteImplementaciones(f);
        System.assertEquals(true, primera.hayMas);
        System.assertEquals(1, principal(primera).filas.size());
        System.assertNotEquals(null, primera.cursorFecha);

        f.cursorFecha = primera.cursorFecha;
        f.cursorId = primera.cursorId;
        ReportesImplementacionesController.Reporte segunda = ReportesImplementacionesController.getReporteImplementaciones(f);
        System.assertEquals(false, segunda.hayMas);
        System.assertEquals(null, segunda.cursorId);
        System.assertEquals(1, principal(segunda).filas.size());
        System.assertNotEquals(principal(primera).filas[0][0], principal(segunda).filas[0][0]);
    }

    @IsTest
    static void sin_fechas_usa_el_corte_del_panel_y_hoy() {
        Date[] r = ReportesImplementacionesController.rango(new ReportesImplementacionesController.Filtros());
        System.assertEquals(ImplementacionesPanelV2Controller.FECHA_INICIO_DATOS, r[0]);
        System.assertEquals(Date.today(), r[1]);
    }

    @IsTest
    static void rechaza_rangos_y_fechas_no_validos() {
        ReportesImplementacionesController.Filtros f = new ReportesImplementacionesController.Filtros();
        f.desde = '2026-09-30';
        f.hasta = '2026-07-01';
        try {
            ReportesImplementacionesController.getReporteImplementaciones(f);
            System.assert(false, 'debió fallar');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('rango de fechas'), e.getMessage());
        }
        f.desde = 'ayer';
        try {
            ReportesImplementacionesController.getReporteProyectos(f);
            System.assert(false, 'debió fallar');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('Fecha no válida'), e.getMessage());
        }
    }

    @IsTest
    static void sin_filtros_no_falla() {
        ReportesImplementacionesController.Reporte r = ReportesImplementacionesController.getReporteImplementaciones(null);
        System.assertEquals(6, r.hojas.size(), 'A&S, DO, Otras y sus encuestas');
    }

    @IsTest
    static void las_entradas_del_lwc_leen_los_filtros_de_un_texto_json() {
        String json = '{"desde":"2026-01-01","hasta":"2026-12-31","mes":"2026-07","etapa":"","incluirPruebas":false,"ids":null}';
        ReportesImplementacionesController.Reporte r = ReportesImplementacionesController.getReporteImplementacionesJson(json);
        System.assertEquals('Reporte_implementaciones_2026-07-01_a_2026-07-31.xlsx', r.archivo, 'el mes del texto se aplicó');
        System.assertEquals('Reporte_proyectos_2026-07-01_a_2026-07-31.xlsx', ReportesImplementacionesController.getReporteProyectosJson(json).archivo);
        System.assertEquals(6, ReportesImplementacionesController.getReporteProyectosJson(null).hojas.size(), 'sin texto usa los valores por defecto');
        try {
            ReportesImplementacionesController.getReporteImplementacionesJson('{no es json');
            System.assert(false, 'debió fallar');
        } catch (AuraHandledException e) {
            System.assert(e.getMessage().contains('filtros del panel'), e.getMessage());
        }
    }

    @IsTest
    static void el_dia_empieza_a_las_cero_horas_de_mexico() {
        Datetime inicio = ReportesImplementacionesController.inicioDelDia(Date.newInstance(2026, 7, 1));
        System.assertEquals(Datetime.newInstanceGmt(2026, 7, 1, 6, 0, 0), inicio, 'México es UTC-6 sin horario de verano desde 2022');
    }

    @IsTest
    static void traduce_la_etiqueta_del_picklist_a_su_valor() {
        Schema.DescribeFieldResult campo = Delivery_y_Desarrollo__c.Soluci_n_adquirida__c.getDescribe();
        System.assertEquals('Evaluatest', ReportesImplementacionesController.valorDePicklist(campo, 'Evaluatest'));
        System.assertEquals('algo que no existe', ReportesImplementacionesController.valorDePicklist(campo, 'algo que no existe'));
    }

    @IsTest
    static void un_registro_finalizado_sin_fecha_de_fin_usa_el_dia_en_que_se_finalizo() {
        Delivery_y_Desarrollo__c base = [SELECT Cuenta_Comercial__c, Oportunidad__c FROM Delivery_y_Desarrollo__c LIMIT 1];
        Delivery_y_Desarrollo__c finalizado = registro('Proyecto', base.Cuenta_Comercial__c, base.Oportunidad__c);
        finalizado.Etapa_del_Proyecto__c = 'Implementación Finalizada';
        finalizado.Fecha_de_Estatus__c = Datetime.newInstanceGmt(2026, 11, 3, 4, 30, 0);   // 2-nov 22:30 en México
        Delivery_y_Desarrollo__c abierto = registro('Proyecto', base.Cuenta_Comercial__c, base.Oportunidad__c);
        abierto.Fecha_de_Estatus__c = Datetime.newInstanceGmt(2026, 11, 3, 4, 30, 0);
        insert new List<Delivery_y_Desarrollo__c>{ finalizado, abierto };

        ReportesImplementacionesController.Filtros f = new ReportesImplementacionesController.Filtros();
        f.desde = '2026-11-02';
        f.hasta = '2026-11-02';
        Set<Id> ids = ReportesImplementacionesController.idsConFinEnRango(f, 'Proyecto', Date.newInstance(2026, 11, 2), Date.newInstance(2026, 11, 2));
        System.assert(ids.contains(finalizado.Id), 'sin fecha de fin, cuenta el día en que se finalizó (hora de México: 2-nov)');
        System.assert(!ids.contains(abierto.Id), 'un registro sin finalizar y sin fecha de fin no sale');
        System.assertEquals(1, principal(ReportesImplementacionesController.getReporteProyectos(f)).filas.size());
        // con fecha de fin capturada, esa manda sobre el día en que se finalizó
        update new Delivery_y_Desarrollo__c(Id = finalizado.Id, Fecha_Fin_de_Implementaci_n__c = Date.newInstance(2026, 10, 2));
        System.assert(!ReportesImplementacionesController.idsConFinEnRango(f, 'Proyecto', Date.newInstance(2026, 11, 2), Date.newInstance(2026, 11, 2)).contains(finalizado.Id));
        System.assert(ReportesImplementacionesController.idsConFinEnRango(f, 'Proyecto', Date.newInstance(2026, 10, 2), Date.newInstance(2026, 10, 2)).contains(finalizado.Id));
    }
    // las hojas por área juntas (A&S, DO, Otras), para las pruebas que no dependen de la separación
    static ReportesImplementacionesController.Hoja principal(ReportesImplementacionesController.Reporte r) { return juntar(r, 0); }
    static ReportesImplementacionesController.Hoja encuestas(ReportesImplementacionesController.Reporte r) { return juntar(r, 3); }
    static ReportesImplementacionesController.Hoja juntar(ReportesImplementacionesController.Reporte r, Integer desde) {
        ReportesImplementacionesController.Hoja h = new ReportesImplementacionesController.Hoja();
        h.nombre = r.hojas[desde].nombre;
        h.columnas = r.hojas[desde].columnas;
        for (Integer i = desde; i < desde + 3; i++) h.filas.addAll(r.hojas[i].filas);
        return h;
    }

    @IsTest
    static void separa_por_area_segun_la_solucion() {
        System.assertEquals('A&S', ReportesImplementacionesController.areaDe('Nuevo Evaluatest'));
        System.assertEquals('A&S', ReportesImplementacionesController.areaDe('Evou'));
        System.assertEquals('DO', ReportesImplementacionesController.areaDe('Entorno+ NOM035'));
        System.assertEquals('DO', ReportesImplementacionesController.areaDe('Exprésate24h'));
        System.assertEquals('Otras', ReportesImplementacionesController.areaDe('Suite Brivé'));
        System.assertEquals('Otras', ReportesImplementacionesController.areaDe(null));
        ReportesImplementacionesController.Reporte r = ReportesImplementacionesController.getReporteImplementaciones(q3());
        System.assertEquals(1, r.hojas[0].filas.size(), 'la de Evaluatest');
        System.assertEquals(1, r.hojas[1].filas.size(), 'la de Entorno+');
    }

}
