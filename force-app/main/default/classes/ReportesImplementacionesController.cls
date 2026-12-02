/**
 * Reportes en Excel del panel de implementaciones (LWC implementacionesDescargaV2). Solo lectura.
 *
 *   getReporteImplementaciones  -> Reporte 1: Tipo de Ejecución = Implementación; hojas por área
 *   getReporteProyectos         -> Reporte 2: Tipo de Ejecución = Proyecto; hojas por área
 *
 * El rango de fechas (inclusivo) se aplica SIEMPRE a la fecha de fin, la misma regla del panel (ImplementacionesPanelV2Controller.fechaFin):
 * Fecha_Fin_de_Implementaci_n__c y, si falta en un registro ya finalizado, el día en que se marcó finalizado. Lo que no tiene
 * fecha de fin y no está finalizado no sale en el reporte. Las columnas salen en el
 * orden y con el texto de la especificación; fórmulas y horas se exportan tal como las guarda Salesforce (no se recalcula).
 * Una consulta por reporte (sin SOQL en ciclos): para soportar miles de filas sin pasar el límite de memoria y de respuesta,
 * primero se calcula qué registros caen en el rango y después la consulta se pagina por llave (CreatedDate, Id) y el componente pide la siguiente página con el cursor que recibe.
 *
 * Cada reporte se separa por área (A&S, DO y Otras) y lleva una hoja de encuestas por área: las encuestas de satisfacción (Encuesta__c) de esos registros, con su estado y
 * calificación (lo no contestado sale "No contestada") y el promedio de las contestadas por registro.
 *
 * with sharing + WITH USER_MODE: cada usuario exporta solo lo que ya tiene permitido ver.
 */
public with sharing class ReportesImplementacionesController {

    static final List<String> AREAS = new List<String>{ 'A&S', 'DO', 'Otras' };
    static final String ZONA = 'America/Mexico_City';
    static final String TIPO_IMPLEMENTACION = 'Implementación';
    static final String TIPO_PROYECTO = 'Proyecto';
    @TestVisible static final String HOJA_ENCUESTAS = 'Encuestas';
    public static final String SIN_RESPONSABLE = '__sin__';
    @TestVisible static Integer tamanoPagina = 1000;

    // ---------- forma de la entrada y de la respuesta ----------

    /** Los filtros que el panel ya tiene (nada nuevo). Las fechas llegan como 'aaaa-mm-dd'; mes como 'aaaa-mm'. */
    public class Filtros {
        @AuraEnabled public String desde;
        @AuraEnabled public String hasta;
        @AuraEnabled public String mes;
        @AuraEnabled public String etapa;           // clave de etapa del panel (noIniciada, kickoff, enPausa, ...)
        @AuraEnabled public String cuenta;
        @AuraEnabled public String responsable;     // SIN_RESPONSABLE = registros sin responsable
        @AuraEnabled public String asociado;
        @AuraEnabled public String solucion;        // etiqueta tal como la muestra el panel
        @AuraEnabled public Boolean incluirPruebas;
        @AuraEnabled public List<String> ids;       // filtros que solo el panel conoce (producto, actividades, cambios, horas, área)
        @AuraEnabled public String cursorFecha;     // página siguiente: último CreatedDate (GMT) y Id de la página anterior
        @AuraEnabled public String cursorId;
    }
    public class Columna {
        @AuraEnabled public String encabezado;
        @AuraEnabled public String tipo;            // texto | fecha | numero | porcentaje
    }
    public class Hoja {
        @AuraEnabled public String nombre;
        @AuraEnabled public List<Columna> columnas = new List<Columna>();
        @AuraEnabled public List<List<Object>> filas = new List<List<Object>>();   // String o Decimal, nunca null (vacío = ''); fecha = 'aaaa-mm-dd'
    }
    public class Reporte {
        @AuraEnabled public String archivo;
        @AuraEnabled public String desde;
        @AuraEnabled public String hasta;
        @AuraEnabled public Integer registros;      // registros de esta página
        @AuraEnabled public Boolean hayMas;
        @AuraEnabled public String cursorFecha;
        @AuraEnabled public String cursorId;
        @AuraEnabled public List<Hoja> hojas = new List<Hoja>();
    }

    // ---------- columnas ----------

    // tipo: id | texto | etiqueta (picklist, toLabel) | multi | fechaHora | fecha | fechaFin | numero | bool
    class Col {
        String encabezado; String api; String tipo;
        Col(String encabezado, String api, String tipo) { this.encabezado = encabezado; this.api = api; this.tipo = tipo; }
        String tipoHoja() {
            return tipo == 'fecha' || tipo == 'fechaHora' || tipo == 'fechaFin' ? 'fecha' : tipo == 'numero' ? 'numero' : 'texto';
        }
    }
    class DefHoja {
        String nombre; List<Col> columnas;
        DefHoja(String nombre, List<Col> columnas) { this.nombre = nombre; this.columnas = columnas; }
    }

    static Col c(String encabezado, String api, String tipo) { return new Col(encabezado, api, tipo); }

    // Los textos de cada reporte son los de la especificación, con sus mayúsculas (R1 y R2 no coinciden en dos encabezados).
    static List<Col> columnasPrincipal(String encuesta) {
        return new List<Col>{
            c('Implementación: Id.', 'Id', 'id'),
            c('Nombre comercial de la cuenta', 'Nombre_Comercial_de_la_Cuenta__c', 'texto'),
            c('Implementación: Nombre de la Implementación', 'Name', 'texto'),
            c('Solución Adquirida', 'Soluci_n_adquirida__c', 'etiqueta'),
            c('Responsable de la Implementación', 'Responsable_de_la_Implementaci_n__c', 'etiqueta'),
            c('Consultor Asociado', 'Consultor_Asociado__c', 'multi'),
            c('Etapa del Proyecto/Implementacion', 'Etapa_del_Proyecto__c', 'etiqueta'),
            c('Implementación: Fecha de creación', 'CreatedDate', 'fechaHora'),
            c('Fecha Inicio Implementación', 'Fecha_Inicio_Implementaci_n__c', 'fecha'),
            c('Fecha estimada fin implementación/proyecto', 'Fecha_Acordada_Final_Config__c', 'fecha'),
            c('Fecha fin', 'Fecha_Fin_de_Implementaci_n__c', 'fechaFin'),
            c('Fecha Sesión Final Cliente', 'Fecha_Sesion_Final_Cliente__c', 'fecha'),
            c('Fecha Envío Acta de Entrega', 'Fecha_Envio_Acta_Entrega__c', 'fecha'),
            c('Fecha Recibo VoBo Cliente', 'Fecha_Recibo_VoBo_Cliente__c', 'fecha'),
            c('Vencimiento de Implementación', 'Vencimiento_de_Implementaci_n__c', 'texto'),
            c('Horas Contratadas', 'Horas_Contratadas__c', 'numero'),
            c('Horas Consumidas', 'Horas__c', 'numero'),
            c('Horas Disponibles', 'Horas_Disponibles__c', 'numero'),
            c('Acta de entrega firmada cliente', 'Acta_de_Entrega_Firmada_Cliente__c', 'bool'),
            c(encuesta, 'Encuesta_de_Satisfaccion__c', 'bool'),
            c('Satisfacion del Cliente', 'Satisfacion_del_Cliente__c', 'numero'),
            c('Comentarios Sesión final', 'Comentarios_Sesion_Final__c', 'texto')
        };
    }

    // ---------- entradas del LWC ----------

    /**
     * Entradas del LWC: los filtros viajan como texto JSON (un objeto Apex como parámetro de Aura puede llegar vacío y el reporte
     * saldría con los valores por defecto). Devuelven lo mismo que getReporteImplementaciones / getReporteProyectos.
     */
    @AuraEnabled
    public static Reporte getReporteImplementacionesJson(String filtros) {
        return getReporteImplementaciones(leerFiltros(filtros));
    }

    @AuraEnabled
    public static Reporte getReporteProyectosJson(String filtros) {
        return getReporteProyectos(leerFiltros(filtros));
    }

    static Filtros leerFiltros(String texto) {
        try {
            return String.isBlank(texto) ? null : (Filtros) JSON.deserialize(texto, Filtros.class);
        } catch (JSONException e) {
            AuraHandledException ex = new AuraHandledException(e.getMessage());
            ex.setMessage('No se pudieron leer los filtros del panel: ' + e.getMessage());
            throw ex;
        }
    }

    public static Reporte getReporteImplementaciones(Filtros filtros) {
        return generar(filtros, TIPO_IMPLEMENTACION, 'implementaciones', new List<DefHoja>{
            new DefHoja('A&S', columnasPrincipal('Encuesta de Satisfacción Enviada'))
        });
    }

    public static Reporte getReporteProyectos(Filtros filtros) {
        return generar(filtros, TIPO_PROYECTO, 'proyectos', new List<DefHoja>{
            new DefHoja('A&S', columnasPrincipal('Encuesta de Satisfacción enviada'))
        });
    }

    // ---------- armado ----------

    static Reporte generar(Filtros filtros, String tipo, String nombreArchivo, List<DefHoja> hojas) {
        try {
            Filtros f = filtros == null ? new Filtros() : filtros;
            Date[] rango = rango(f);
            List<Delivery_y_Desarrollo__c> registros = consultar(f, tipo, idsConFinEnRango(f, tipo, rango[0], rango[1]), hojas);

            Reporte salida = new Reporte();
            salida.desde = String.valueOf(rango[0]);
            salida.hasta = String.valueOf(rango[1]);
            salida.archivo = 'Reporte_' + nombreArchivo + '_' + salida.desde + '_a_' + salida.hasta + '.xlsx';
            salida.hayMas = registros.size() > tamanoPagina;
            if (salida.hayMas) registros.remove(registros.size() - 1);
            salida.registros = registros.size();
            if (salida.hayMas) {
                Delivery_y_Desarrollo__c ultimo = registros[registros.size() - 1];
                salida.cursorFecha = ultimo.CreatedDate.formatGmt('yyyy-MM-dd HH:mm:ss');
                salida.cursorId = ultimo.Id;
            }
            // siempre salen las seis hojas (las páginas se juntan por posición); el componente quita las de "Otras" si quedan vacías
            Map<String, List<Delivery_y_Desarrollo__c>> porArea = new Map<String, List<Delivery_y_Desarrollo__c>>();
            for (String area : AREAS) porArea.put(area, new List<Delivery_y_Desarrollo__c>());
            for (Delivery_y_Desarrollo__c r : registros) porArea.get(areaDe(r.Soluci_n_adquirida__c)).add(r);
            for (String area : AREAS) salida.hojas.add(armarHoja(new DefHoja(area, hojas[0].columnas), porArea.get(area)));
            for (String area : AREAS) {
                Hoja encuestas = armarEncuestas(porArea.get(area));
                encuestas.nombre = HOJA_ENCUESTAS + ' ' + area;
                salida.hojas.add(encuestas);
            }
            return salida;
        } catch (Exception e) {
            AuraHandledException ex = new AuraHandledException(e.getMessage());
            ex.setMessage('No se pudo generar el reporte: ' + e.getMessage());
            throw ex;
        }
    }

    /** Área según la solución: Atracción y Selección (A&S), Desarrollo Organizacional (DO); lo demás, "Otras" (nada se pierde). */
    @TestVisible static String areaDe(String solucion) {
        String s = solucion == null ? '' : solucion.toLowerCase();
        // "contiene" y no "empieza con": aquí existe "Nuevo Evaluatest"
        if (s.startsWith('entorno') || s.startsWith('exprésate')) return 'DO';
        if (s.contains('evaluatest') || s.startsWith('evou') || s.startsWith('etegrity')) return 'A&S';
        return 'Otras';
    }

    static Hoja armarHoja(DefHoja d, List<Delivery_y_Desarrollo__c> registros) {
        Hoja h = new Hoja();
        h.nombre = d.nombre;
        for (Col col : d.columnas) {
            Columna columna = new Columna();
            columna.encabezado = col.encabezado;
            columna.tipo = col.tipoHoja();
            h.columnas.add(columna);
        }
        for (Delivery_y_Desarrollo__c r : registros) {
            List<Object> fila = new List<Object>();
            for (Col col : d.columnas) fila.add(valor(r, col));
            h.filas.add(fila);
        }
        return h;
    }

    // ---------- hoja de encuestas ----------

    static final List<String> COLUMNAS_ENCUESTAS = new List<String>{
        'ID Implementación|texto', 'Nombre comercial de la cuenta|texto', 'Implementación: Nombre de la Implementación|texto',
        'Responsable de la Implementación|texto', 'Solución Adquirida|texto', 'Encuesta|texto', 'Destinatario|texto', 'Toque|numero', 'Especialista|texto',
        'Estado de la encuesta|texto', 'Estatus detallado|texto', 'Fecha de envío|fecha', 'Fecha de respuesta|fecha',
        'Calificación|numero', 'Promedio de calificación|numero'
    };

    /** Estado simple: lo que no se ha contestado (pendiente, enviada o vencida) sale "No contestada"; las reenviadas, "Reemplazada". */
    @TestVisible static String estadoEncuesta(String estatus) {
        if (estatus == 'Contestada') return 'Contestada';
        if (estatus == 'Reemplazada') return 'Reemplazada';
        return 'No contestada';
    }

    /**
     * Encuestas de satisfacción (Encuesta__c) de los registros de esta página, una fila por encuesta (cada toque es una) con el ID de su registro y
     * el promedio de las contestadas. Los registros sin encuestas no salen en esta hoja.
     */
    static Hoja armarEncuestas(List<Delivery_y_Desarrollo__c> registros) {
        Hoja h = new Hoja();
        h.nombre = HOJA_ENCUESTAS;
        for (String texto : COLUMNAS_ENCUESTAS) {
            Columna c = new Columna();
            c.encabezado = texto.substringBefore('|');
            c.tipo = texto.substringAfter('|');
            h.columnas.add(c);
        }
        Set<Id> ids = new Map<Id, Delivery_y_Desarrollo__c>(registros).keySet();
        if (ids.isEmpty()) return h;
        Map<Id, List<Encuesta__c>> porRegistro = new Map<Id, List<Encuesta__c>>();
        for (Encuesta__c e : [
            SELECT Implementacion__c, Definicion__c, Correo_Destinatario__c, Es_Adicional__c, Numero_Toque__c, Estatus__c, Estatus_Efectivo__c, Fecha_Envio__c, Fecha_Respuesta__c, Puntaje__c
            FROM Encuesta__c WHERE Implementacion__c IN :ids WITH USER_MODE ORDER BY CreatedDate ASC, Id ASC
        ]) {
            if (!porRegistro.containsKey(e.Implementacion__c)) porRegistro.put(e.Implementacion__c, new List<Encuesta__c>());
            porRegistro.get(e.Implementacion__c).add(e);
        }
        for (Delivery_y_Desarrollo__c r : registros) {
            List<Encuesta__c> suyas = porRegistro.get(r.Id);
            if (suyas == null) continue;
            Decimal suma = 0;
            Integer n = 0;
            for (Encuesta__c e : suyas) {
                if (e.Estatus__c == 'Contestada' && e.Puntaje__c != null) { suma += e.Puntaje__c; n++; }
            }
            Object promedio = n == 0 ? '' : (Object) (suma / n).setScale(2);
            for (Encuesta__c e : porToques(suyas)) {
                h.filas.add(new List<Object>{
                    String.valueOf(r.Id).left(15),
                    r.Nombre_Comercial_de_la_Cuenta__c == null ? '' : (Object) r.Nombre_Comercial_de_la_Cuenta__c,
                    r.Name,
                    r.Responsable_de_la_Implementaci_n__c == null ? '' : (Object) r.Responsable_de_la_Implementaci_n__c,
                    r.Soluci_n_adquirida__c == null ? '' : (Object) r.Soluci_n_adquirida__c,
                    e.Definicion__c == null ? '' : (Object) e.Definicion__c,
                    e.Correo_Destinatario__c == null ? '' : (Object) e.Correo_Destinatario__c,
                    e.Numero_Toque__c == null ? '' : (Object) e.Numero_Toque__c.intValue(),
                    // Especialista: el responsable actual del registro (la copia de la encuesta no se actualiza)
                    r.Responsable_de_la_Implementaci_n__c == null ? '' : (Object) r.Responsable_de_la_Implementaci_n__c,
                    estadoEncuesta(e.Estatus__c),
                    e.Estatus_Efectivo__c == null ? '' : (Object) e.Estatus_Efectivo__c,
                    e.Fecha_Envio__c == null ? '' : (Object) e.Fecha_Envio__c.format('yyyy-MM-dd', ZONA),
                    e.Fecha_Respuesta__c == null ? '' : (Object) e.Fecha_Respuesta__c.format('yyyy-MM-dd', ZONA),
                    e.Puntaje__c == null || e.Estatus__c != 'Contestada' ? '' : (Object) e.Puntaje__c,
                    promedio
                });
            }
        }
        return h;
    }

    /**
     * Junta los toques de una misma persona y encuesta (el contacto del registro, o cada asistente adicional por su correo)
     * y los deja en orden de toque. Las encuestas llegan por fecha de creación.
     */
    static List<Encuesta__c> porToques(List<Encuesta__c> encuestas) {
        Map<String, List<Encuesta__c>> grupos = new Map<String, List<Encuesta__c>>();
        for (Encuesta__c e : encuestas) {
            String llave = e.Definicion__c + '|' + (e.Es_Adicional__c ? e.Correo_Destinatario__c : '');
            if (!grupos.containsKey(llave)) grupos.put(llave, new List<Encuesta__c>());
            grupos.get(llave).add(e);
        }
        List<Encuesta__c> ordenadas = new List<Encuesta__c>();
        for (List<Encuesta__c> grupo : grupos.values()) ordenadas.addAll(grupo);
        return ordenadas;
    }

    static Object valor(Delivery_y_Desarrollo__c r, Col col) {
        // Fecha fin: la misma regla del panel (la capturada o, si falta en un registro finalizado, el día en que se finalizó)
        if (col.tipo == 'fechaFin') {
            Date fin = finPorRegistro.get(r.Id);
            return fin == null ? '' : (Object) String.valueOf(fin);
        }
        Object v = r.get(col.api);
        // Aura descarta los null dentro de una lista y recorre las celdas siguientes: una celda vacía viaja como ''
        if (v == null) return '';
        switch on col.tipo {
            when 'id' { return String.valueOf(r.Id).left(15); }   // el Id de 18 es el de 15 más una suma de control
            when 'fechaHora' { return ((Datetime) v).format('yyyy-MM-dd', ZONA); }
            when 'fecha' { return String.valueOf((Date) v); }
            when 'numero' { return (Decimal) v; }
            when 'bool' { return (Boolean) v ? 'Sí' : 'No'; }
            when 'multi' { return ((String) v).replace(';', '; '); }
            when else { return String.valueOf(v); }
        }
    }

    // ---------- consulta ----------

    // una sola consulta con los campos de todas las hojas del reporte
    static List<Delivery_y_Desarrollo__c> consultar(Filtros f, String tipo, Set<Id> idsEnRango, List<DefHoja> hojas) {
        Set<String> campos = new Set<String>{ 'Id', 'CreatedDate' };
        Set<String> yaPedidos = new Set<String>{ 'Id', 'CreatedDate' };
        for (DefHoja d : hojas) {
            for (Col col : d.columnas) {
                if (!yaPedidos.add(col.api)) continue;
                campos.add(col.tipo == 'etiqueta' || col.tipo == 'multi' ? 'toLabel(' + col.api + ')' : col.api);
            }
        }

        Map<String, Object> binds = new Map<String, Object>{
            'tipo' => tipo,
            'idsEnRango' => idsEnRango,
            'limite' => tamanoPagina + 1
        };
        String donde = ' WHERE Tipo_de_Ejecucion__c = :tipo AND Id IN :idsEnRango';
        donde += filtrosDelPanel(f, binds);
        if (String.isNotBlank(f.cursorFecha) && String.isNotBlank(f.cursorId)) {
            binds.put('cursorFecha', Datetime.valueOfGmt(f.cursorFecha));
            binds.put('cursorId', (Id) f.cursorId);
            donde += ' AND (CreatedDate > :cursorFecha OR (CreatedDate = :cursorFecha AND Id > :cursorId))';
        }
        String consulta = 'SELECT ' + String.join(new List<String>(campos), ', ') + ' FROM Delivery_y_Desarrollo__c' + donde
            + ' ORDER BY CreatedDate ASC, Id ASC LIMIT :limite';
        // AccessLevel.USER_MODE equivale a WITH USER_MODE (no se pueden poner los dos en una consulta dinámica)
        return (List<Delivery_y_Desarrollo__c>) Database.queryWithBinds(consulta, binds, AccessLevel.USER_MODE);
    }

    // fecha de fin (regla del panel) de los registros evaluados en idsConFinEnRango; la columna "Fecha fin" la lee de aquí porque
    // la consulta del reporte trae la etapa como etiqueta (toLabel) y fechaFin() necesita el valor de API
    static Map<Id, Date> finPorRegistro = new Map<Id, Date>();

    /** Ids de los registros (con los filtros del panel) cuya fecha de fin cae en [desde, hasta]. */
    @TestVisible static Set<Id> idsConFinEnRango(Filtros f, String tipo, Date desde, Date hasta) {
        Map<String, Object> binds = new Map<String, Object>{ 'tipo' => tipo };
        String donde = ' WHERE Tipo_de_Ejecucion__c = :tipo' + filtrosDelPanel(f, binds);
        Set<Id> salida = new Set<Id>();
        for (Delivery_y_Desarrollo__c r : (List<Delivery_y_Desarrollo__c>) Database.queryWithBinds(
                'SELECT Id, Etapa_del_Proyecto__c, Fecha_Fin_de_Implementaci_n__c, Fecha_de_Estatus__c FROM Delivery_y_Desarrollo__c' + donde,
                binds, AccessLevel.USER_MODE)) {
            Date fin = ImplementacionesPanelV2Controller.fechaFin(r);
            finPorRegistro.put(r.Id, fin);
            if (fin != null && fin >= desde && fin <= hasta) salida.add(r.Id);
        }
        return salida;
    }

    // mismos criterios que pasaFiltros del panel; solo los que existen allí
    static String filtrosDelPanel(Filtros f, Map<String, Object> binds) {
        String donde = '';
        if (String.isNotBlank(f.etapa)) {
            Set<String> etapas = new Set<String>();
            for (String original : ImplementacionesPanelV2Controller.ETAPAS.keySet()) {
                if (ImplementacionesPanelV2Controller.ETAPAS.get(original) == f.etapa) etapas.add(original);
            }
            binds.put('etapas', etapas);
            donde += ' AND Etapa_del_Proyecto__c IN :etapas';
        }
        if (String.isNotBlank(f.cuenta)) {
            binds.put('cuenta', f.cuenta);
            donde += ' AND (Cuenta_Comercial__r.Name = :cuenta OR (Cuenta_Comercial__c = null AND Nombre_Comercial_de_la_Cuenta__c = :cuenta))';
        }
        if (f.responsable == SIN_RESPONSABLE) {
            donde += ' AND Responsable_de_la_Implementaci_n__c = null';
        } else if (String.isNotBlank(f.responsable)) {
            binds.put('responsable', valorDePicklist(Delivery_y_Desarrollo__c.Responsable_de_la_Implementaci_n__c.getDescribe(), f.responsable));
            donde += ' AND Responsable_de_la_Implementaci_n__c = :responsable';
        }
        if (String.isNotBlank(f.asociado)) {
            binds.put('asociado', valorDePicklist(Delivery_y_Desarrollo__c.Consultor_Asociado__c.getDescribe(), f.asociado));
            donde += ' AND Consultor_Asociado__c INCLUDES (:asociado)';
        }
        if (String.isNotBlank(f.solucion)) {
            binds.put('solucion', valorDePicklist(Delivery_y_Desarrollo__c.Soluci_n_adquirida__c.getDescribe(), f.solucion));
            donde += ' AND Soluci_n_adquirida__c = :solucion';
        }
        if (f.incluirPruebas != true) {
            binds.put('prueba', ImplementacionesPanelV2Controller.CUENTA_PRUEBA);
            donde += ' AND (Cuenta_Comercial__c = null OR (NOT Cuenta_Comercial__r.Name LIKE :prueba))';
        }
        if (f.ids != null) {
            Set<Id> ids = new Set<Id>();
            for (String texto : f.ids) {
                try { ids.add((Id) texto); } catch (Exception e) { continue; }
            }
            binds.put('ids', ids);
            donde += ' AND Id IN :ids';
        }
        return donde;
    }

    // el panel muestra etiquetas (toLabel); la consulta necesita el valor guardado
    @TestVisible static String valorDePicklist(Schema.DescribeFieldResult campo, String etiqueta) {
        for (Schema.PicklistEntry p : campo.getPicklistValues()) {
            if (p.getLabel() == etiqueta || p.getValue() == etiqueta) return p.getValue();
        }
        return etiqueta;
    }

    // ---------- fechas ----------

    /**
     * Rango [desde, hasta] del reporte. El mes del panel se vuelve rango; sin fechas, desde el corte del panel hasta hoy.
     * Siempre se aplica a la fecha de fin: el selector "campo de fecha" del panel no cambia el reporte.
     */
    @TestVisible static Date[] rango(Filtros f) {
        Date desde = leerFecha(f.desde);
        Date hasta = leerFecha(f.hasta);
        if (String.isNotBlank(f.mes) && f.mes.length() >= 7) {
            Date primero = Date.newInstance(Integer.valueOf(f.mes.substring(0, 4)), Integer.valueOf(f.mes.substring(5, 7)), 1);
            Date ultimo = primero.addMonths(1).addDays(-1);
            if (desde == null || desde < primero) desde = primero;
            if (hasta == null || hasta > ultimo) hasta = ultimo;
        }
        if (desde == null) desde = ImplementacionesPanelV2Controller.FECHA_INICIO_DATOS;
        if (hasta == null) hasta = Date.today();
        if (desde > hasta) throw new ReporteException('El rango de fechas no es válido: ' + desde + ' es posterior a ' + hasta + '.');
        return new Date[]{ desde, hasta };
    }

    static Date leerFecha(String texto) {
        if (String.isBlank(texto)) return null;
        try {
            return Date.valueOf(texto.left(10));
        } catch (Exception e) {
            throw new ReporteException('Fecha no válida: ' + texto);
        }
    }

    // 00:00 en hora de Ciudad de México expresado en GMT, que es lo que compara CreatedDate
    @TestVisible static Datetime inicioDelDia(Date dia) {
        Datetime gmt = Datetime.newInstanceGmt(dia, Time.newInstance(0, 0, 0, 0));
        return gmt.addSeconds(-(TimeZone.getTimeZone(ZONA).getOffset(gmt) / 1000));
    }

    public class ReporteException extends Exception {}
}
