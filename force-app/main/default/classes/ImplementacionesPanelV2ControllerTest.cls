@IsTest
private class ImplementacionesPanelV2ControllerTest {

    @TestSetup
    static void preparar() {
        Account cuenta = new Account(Name = 'Cuenta Implementaciones Prueba');
        Account patito = new Account(Name = 'Patito Sa de CV');
        insert new List<Account>{ cuenta, patito };

        Opportunity oportunidad = new Opportunity(
            Name = 'Oportunidad Implementaciones Prueba',
            AccountId = cuenta.Id,
            StageName = 'Demostrar valor',
            LeadSource = 'Outbound (push)',
            CloseDate = Date.today().addDays(30)
        );
        insert oportunidad;

        insert new List<Delivery_y_Desarrollo__c>{
            new Delivery_y_Desarrollo__c(Name = 'Implementación vigente', Tipo_de_Ejecucion__c = 'Implementación',
                Etapa_del_Proyecto__c = 'Recepción de Insumos', Oportunidad__c = oportunidad.Id, Cuenta_Comercial__c = cuenta.Id,
                Soluci_n_adquirida__c = 'Evaluatest', Horas_Contratadas__c = 20),
            new Delivery_y_Desarrollo__c(Name = 'Proyecto vigente', Tipo_de_Ejecucion__c = 'Proyecto',
                Etapa_del_Proyecto__c = 'No iniciada', Oportunidad__c = oportunidad.Id, Cuenta_Comercial__c = cuenta.Id),
            new Delivery_y_Desarrollo__c(Name = 'Cuenta de prueba: no debe aparecer', Tipo_de_Ejecucion__c = 'Implementación',
                Etapa_del_Proyecto__c = 'Kick Off', Oportunidad__c = oportunidad.Id, Cuenta_Comercial__c = patito.Id)
        };
    }

    // los flows de la org renombran los registros al crearlos: se identifican por su cuenta y tipo, no por el nombre
    static Id idDe(String cuenta, String tipo) {
        List<Delivery_y_Desarrollo__c> r = [
            SELECT Id FROM Delivery_y_Desarrollo__c
            WHERE Cuenta_Comercial__r.Name = :cuenta AND Tipo_de_Ejecucion__c = :tipo
        ];
        System.assertEquals(1, r.size(), 'datos de prueba: ' + cuenta + ' ' + tipo);
        return r[0].Id;
    }

    static Map<Id, ImplementacionesPanelV2Controller.Implementacion> porId(Boolean pruebas) {
        Map<Id, ImplementacionesPanelV2Controller.Implementacion> m = new Map<Id, ImplementacionesPanelV2Controller.Implementacion>();
        for (ImplementacionesPanelV2Controller.Implementacion i : ImplementacionesPanelV2Controller.obtenerImplementaciones(pruebas)) m.put(i.id, i);
        return m;
    }

    @IsTest
    static void trae_solo_etapas_vigentes_y_separa_el_tipo() {
        Id implementacion = idDe('Cuenta Implementaciones Prueba', 'Implementación');
        Id proyecto = idDe('Cuenta Implementaciones Prueba', 'Proyecto');
        Id deCuentaPrueba = idDe('Patito Sa de CV', 'Implementación');
        Map<Id, ImplementacionesPanelV2Controller.Implementacion> r = porId(false);
        System.assert(r.containsKey(implementacion));
        System.assert(r.containsKey(proyecto));
        System.assert(!r.containsKey(deCuentaPrueba), 'la cuenta de pruebas se oculta por defecto');
        System.assertEquals('Implementación', r.get(implementacion).tipo);
        System.assertEquals('Proyecto', r.get(proyecto).tipo);
        System.assertEquals('Oportunidad Implementaciones Prueba', r.get(implementacion).oportunidad, 'el nombre de la oportunidad alimenta el CSV');
        // la etapa del panel sale del mapa de etapas vigentes
        System.assertEquals(ImplementacionesPanelV2Controller.ETAPAS.get(r.get(implementacion).etapaOriginal), r.get(implementacion).etapa);
    }

    @IsTest
    static void agrupa_los_productos_de_cada_oportunidad_sin_repetir() {
        Id oportunidadA = '006000000000001AAA';
        Id oportunidadB = '006000000000002AAA';
        String lineasJson = '[' +
            '{"attributes":{"type":"OpportunityLineItem"},"OpportunityId":"' + oportunidadA + '","Product2":{"attributes":{"type":"Product2"},"Name":"Licencia Evou","Categoria__c":"LICENCIA"}},' +
            '{"attributes":{"type":"OpportunityLineItem"},"OpportunityId":"' + oportunidadA + '","Product2":{"attributes":{"type":"Product2"},"Name":"Licencia Evou","Categoria__c":"LICENCIA"}},' +
            '{"attributes":{"type":"OpportunityLineItem"},"OpportunityId":"' + oportunidadA + '","Product2":{"attributes":{"type":"Product2"},"Name":"Hora Consultoría"}},' +
            '{"attributes":{"type":"OpportunityLineItem"},"OpportunityId":"' + oportunidadB + '","Product2":{"attributes":{"type":"Product2"},"Name":"Póliza","Categoria__c":"SERVICIOS IMPLEMENTACIÓN"}},' +
            '{"attributes":{"type":"OpportunityLineItem"},"OpportunityId":"' + oportunidadB + '"}' +
            ']';
        List<OpportunityLineItem> lineas = (List<OpportunityLineItem>) JSON.deserialize(lineasJson, List<OpportunityLineItem>.class);
        Map<Id, List<ImplementacionesPanelV2Controller.Producto>> r = ImplementacionesPanelV2Controller.agruparProductos(lineas);
        System.assertEquals(2, r.get(oportunidadA).size(), 'el mismo producto en dos líneas cuenta una vez');
        System.assertEquals('Licencia Evou', r.get(oportunidadA)[0].nombre);
        System.assertEquals('LICENCIA', r.get(oportunidadA)[0].categoria);
        System.assertEquals(null, r.get(oportunidadA)[1].categoria, 'un producto sin categoría queda con categoría vacía');
        System.assertEquals(1, r.get(oportunidadB).size(), 'una línea sin producto no suma nada');
        System.assertEquals('SERVICIOS IMPLEMENTACIÓN', r.get(oportunidadB)[0].categoria);
        System.assertEquals(0, ImplementacionesPanelV2Controller.agruparProductos(new List<OpportunityLineItem>()).size());
    }

    @IsTest
    static void las_etapas_heredadas_no_entran() {
        // el picklist es restringido y no deja crear registros con estos valores: se verifica el mapa de etapas vigentes
        for (String heredada : new List<String>{ 'Entrega del Proyecto', 'Back log', 'Cancelada/o', 'No aplica', 'En Proceso' }) {
            System.assert(!ImplementacionesPanelV2Controller.ETAPAS.containsKey(heredada), heredada + ' no debe estar entre las etapas vigentes');
        }
        System.assertEquals('enProceso', ImplementacionesPanelV2Controller.ETAPAS.get('Recepción de Insumos'));
    }

    @IsTest
    static void la_cuenta_de_pruebas_se_marca_cuando_se_pide() {
        Id deCuentaPrueba = idDe('Patito Sa de CV', 'Implementación');
        Map<Id, ImplementacionesPanelV2Controller.Implementacion> r = porId(true);
        System.assert(r.containsKey(deCuentaPrueba));
        System.assertEquals(true, r.get(deCuentaPrueba).esPrueba);
    }

    @IsTest
    static void cada_registro_trae_todas_las_secciones() {
        Id implementacion = idDe('Cuenta Implementaciones Prueba', 'Implementación');
        ImplementacionesPanelV2Controller.Implementacion i = porId(false).get(implementacion);
        System.assertEquals(ImplementacionesPanelV2Controller.definiciones().size(), i.secciones.size());
    }

    @IsTest
    static void relaciona_la_actividad_con_su_seccion() {
        System.assertEquals('Arranque', ImplementacionesPanelV2Controller.seccionDe('Arranque completado - Cliente').clave);
        System.assertEquals('ConfigInicial',
            ImplementacionesPanelV2Controller.seccionDe('Habilitamiento completado: Configuración inicial de la cuenta - Cliente').clave);
        System.assertEquals('Insumos', ImplementacionesPanelV2Controller.seccionDe('Planeación completada - Cliente').clave);
        System.assertEquals('Insumos', ImplementacionesPanelV2Controller.seccionDe('Recepción de Insumos y Configuración completada - Cliente').clave);
        System.assertEquals(null, ImplementacionesPanelV2Controller.seccionDe('Llamada con el cliente'));
    }

    @IsTest
    static void lee_las_horas_del_resumen_de_la_actividad() {
        System.assertEquals(3.5, ImplementacionesPanelV2Controller.horasDe('Fecha: 31 de agosto de 2026\nDuracion (horas): 3.5\nComentarios: ok'));
        System.assertEquals(null, ImplementacionesPanelV2Controller.horasDe('Fecha: 20 de marzo de 2026\nComentarios: sin horas'));
    }

    @IsTest
    static void controles_de_cambio_sin_corte_fijo() {
        ImplementacionesPanelV2Controller.Cambio nuevo = ImplementacionesPanelV2Controller.cambioDe('2026-08-14 -> 2026-07-24 (2026-10-05 18:12:27Z)');
        System.assertEquals('2026-08-14', nuevo.anterior);
        System.assertEquals('2026-07-24', nuevo.nuevo);
        System.assertEquals(-21, nuevo.dias);
        System.assertNotEquals(null, ImplementacionesPanelV2Controller.cambioDe('2025-09-10 -> 2025-10-09 (2025-10-05 11:38:54Z)'), 'sin corte fijo: el historial completo cuenta');
    }

    @IsTest
    static void las_pausas_no_se_filtran_por_fecha() {
        List<String> lineas = new List<String>{
            '2026-07-14, 2026-10-05 11:38:54Z: paso a Entrega Final (0 h)',
            '2025-01-10, 2025-02-01 08:00:00Z: paso a En Proceso (0 h)'
        };
        System.assertEquals(2, ImplementacionesPanelV2Controller.desdeCorte(lineas).size(), 'sin corte fijo: no se descarta ninguna línea');
    }

    @IsTest
    static void dashboard_trae_implementaciones_con_oportunidad_sin_proyectos_ni_pruebas() {
        Id implementacion = idDe('Cuenta Implementaciones Prueba', 'Implementación');
        Id proyecto = idDe('Cuenta Implementaciones Prueba', 'Proyecto');
        Id deCuentaPrueba = idDe('Patito Sa de CV', 'Implementación');

        Map<Id, ImplementacionesPanelV2Controller.FilaDashboard> m = new Map<Id, ImplementacionesPanelV2Controller.FilaDashboard>();
        for (ImplementacionesPanelV2Controller.FilaDashboard f : ImplementacionesPanelV2Controller.obtenerDashboard(false, false)) m.put(f.id, f);
        System.assert(m.containsKey(implementacion));
        System.assert(!m.containsKey(proyecto), 'el dashboard solo cuenta Implementaciones');
        System.assert(!m.containsKey(deCuentaPrueba), 'la cuenta de pruebas se oculta por defecto');
        System.assertEquals(Date.today().addDays(30), m.get(implementacion).cierre, 'el cierre de la oportunidad define el año fiscal de cada reporte');
        System.assertEquals('Recepción de Insumos', m.get(implementacion).etapa, 'trae la etapa real, sin el mapa del panel');
        System.assertEquals(20, m.get(implementacion).horasContratadas);

        Set<Id> conPruebas = new Set<Id>();
        for (ImplementacionesPanelV2Controller.FilaDashboard f : ImplementacionesPanelV2Controller.obtenerDashboard(true, false)) conPruebas.add(f.id);
        System.assert(conPruebas.contains(deCuentaPrueba));

        // "sistema nuevo": solo lo creado desde el corte (estos datos se crearon hoy, antes del corte de 2026-09-24 o después según la fecha de prueba)
        Boolean creadoDesdeCorte = Date.today() >= ImplementacionesPanelV2Controller.FECHA_INICIO_DATOS;
        System.assertEquals(creadoDesdeCorte, !ImplementacionesPanelV2Controller.obtenerDashboard(false, true).isEmpty(),
            'con el interruptor solo entra lo creado desde el corte');
    }

    // ---------- registros mal creados ----------

    // argumentos: casillaSi, ganada, confirma, tieneProducto, antes de la liberación, con responsable
    static String clave(List<String> d) {
        return d == null ? 'ok' : d[0] + '-' + d[1];
    }

    @IsTest
    static void malCreadaSinProductoSigueLaJerarquiaDeLosReportes() {
        System.assertEquals('sinProducto-1', clave(ImplementacionesPanelV2Controller.clasificarMalCreada(false, true, false, false, true, true)), 'casilla no marcada gana');
        System.assertEquals('sinProducto-3', clave(ImplementacionesPanelV2Controller.clasificarMalCreada(true, false, false, false, true, true)), 'anterior a la liberación');
        System.assertEquals('sinProducto-4', clave(ImplementacionesPanelV2Controller.clasificarMalCreada(true, false, false, false, false, true)), 'oportunidad no ganada');
        System.assertEquals('sinProducto-5', clave(ImplementacionesPanelV2Controller.clasificarMalCreada(true, true, false, false, false, false)), 'sin responsable');
        System.assertEquals('sinProducto-6', clave(ImplementacionesPanelV2Controller.clasificarMalCreada(true, true, false, false, false, true)), 'con responsable');
    }

    @IsTest
    static void malCreadaPorAsignarResponsableYCumplimiento() {
        System.assertEquals('sinResponsable-1', clave(ImplementacionesPanelV2Controller.clasificarMalCreada(false, true, false, true, false, false)));
        System.assertEquals('sinResponsable-3', clave(ImplementacionesPanelV2Controller.clasificarMalCreada(true, false, false, true, false, false)));
        System.assertEquals('sinResponsable-4', clave(ImplementacionesPanelV2Controller.clasificarMalCreada(true, true, false, true, false, false)));
        // "Confirma sin productos" no cuenta como producto: sigue siendo "sin producto" (los reportes piden validarlo con el asesor)
        System.assertEquals('sinProducto-5', clave(ImplementacionesPanelV2Controller.clasificarMalCreada(true, true, true, false, false, false)));
        System.assertEquals('ok', clave(ImplementacionesPanelV2Controller.clasificarMalCreada(true, true, false, true, false, true)), 'producto y responsable');
        System.assertEquals('sinProducto-6', clave(ImplementacionesPanelV2Controller.clasificarMalCreada(true, true, true, false, false, true)), 'confirma sin productos no sustituye al producto');
    }

    @IsTest
    static void malCreadaMarcaSiTambienLeFaltaElResponsable() {
        Opportunity ganada = new Opportunity(StageName = 'Ganado', Lleva_implementaci_n_o_proyecto__c = 'Si');
        Delivery_y_Desarrollo__c sinNada = new Delivery_y_Desarrollo__c(Name = 'Sin nada', Oportunidad__r = ganada);
        ImplementacionesPanelV2Controller.MalCreada ambos = ImplementacionesPanelV2Controller.armarMalCreada(sinNada, false);
        System.assertEquals(ImplementacionesPanelV2Controller.SIN_PRODUCTO, ambos.categoria);
        System.assertEquals(true, ambos.sinResponsable, 'Sin producto y sin responsable a la vez');
        Delivery_y_Desarrollo__c conResponsable = new Delivery_y_Desarrollo__c(Name = 'Con responsable',
            Responsable_de_la_Implementaci_n__c = 'Alguien', Oportunidad__r = ganada);
        ImplementacionesPanelV2Controller.MalCreada soloProducto = ImplementacionesPanelV2Controller.armarMalCreada(conResponsable, false);
        System.assertEquals(false, soloProducto.sinResponsable);
    }

    @IsTest
    static void obtenerMalCreadasTraeLasQueNoCumplen() {
        Test.startTest();
        List<ImplementacionesPanelV2Controller.MalCreada> malas = ImplementacionesPanelV2Controller.obtenerMalCreadas();
        Test.stopTest();
        // las de prueba cuelgan de una oportunidad abierta (no Ganada) y sin productos
        System.assert(!malas.isEmpty(), 'Los registros de prueba no cumplen las reglas');
        for (ImplementacionesPanelV2Controller.MalCreada m : malas) {
            System.assertEquals(ImplementacionesPanelV2Controller.SIN_PRODUCTO, m.categoria);
            System.assertNotEquals(null, m.codigo);
            System.assertEquals(false, m.tieneProducto);
            System.assertEquals('Demostrar valor', m.etapaOportunidad);
        }
    }

    @IsTest
    static void la_fecha_de_fin_cae_en_el_dia_de_finalizacion_si_falta() {
        Delivery_y_Desarrollo__c r = new Delivery_y_Desarrollo__c(Etapa_del_Proyecto__c = 'Implementación Finalizada',
            Fecha_de_Estatus__c = Datetime.newInstanceGmt(2026, 11, 3, 4, 30, 0));
        System.assertEquals(Date.newInstance(2026, 11, 2), ImplementacionesPanelV2Controller.fechaFin(r), 'hora de México, no GMT');
        r.Fecha_Fin_de_Implementaci_n__c = Date.newInstance(2026, 10, 2);
        System.assertEquals(Date.newInstance(2026, 10, 2), ImplementacionesPanelV2Controller.fechaFin(r), 'la fecha capturada manda');
        r.Fecha_Fin_de_Implementaci_n__c = null;
        r.Etapa_del_Proyecto__c = 'Entrega Final';
        System.assertEquals(null, ImplementacionesPanelV2Controller.fechaFin(r), 'sin finalizar no hay fecha de fin');
    }
}
