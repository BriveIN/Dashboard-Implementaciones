import { LightningElement, api } from "lwc";
import { NavigationMixin } from "lightning/navigation";
import obtenerMalCreadas from "@salesforce/apex/ImplementacionesPanelV2Controller.obtenerMalCreadas";

/*
 * Registros mal creados de la vista Dashboard: implementaciones y proyectos que no cumplen las reglas del flow "Generación Módulo
 * Implementación" ni de los reportes de la carpeta "Depuración módulos Cap. e Impl.". El diagnóstico lo calcula Apex
 * (ImplementacionesPanelV2Controller.clasificarMalCreada); aquí solo se filtra, ordena y pagina.
 * Es independiente del resto del Dashboard: pide sus propios datos y un fallo aquí no afecta a las demás secciones.
 */

const PASO_FILAS = 50;
const fmtNum = new Intl.NumberFormat("es-MX", { maximumFractionDigits: 0 });
const fmtFecha = new Intl.DateTimeFormat("es-MX", { day: "2-digit", month: "short", year: "numeric" });
const textoFecha = (f) => (f ? fmtFecha.format(f) : "—");
const siNo = (v) => (v ? "Sí" : "No");
const COLUMNAS_TEXTO = new Set(["nombre", "empresa", "tipo", "diagnostico", "oportunidad", "etapaOportunidad", "casilla", "propietarioOportunidad", "responsable", "etapa", "creadaPor"]);

const PERIODOS = [
  { valor: "todos", etiqueta: "Todos" },
  { valor: "antes", etiqueta: "Antes del 25/09/2026" },
  { valor: "despues", etiqueta: "Desde el 25/09/2026" }
];

const COLUMNAS = [
  // qué registro es
  { campo: "nombre", etiqueta: "Implementación", texto: (f) => f.nombre || f.id },
  { campo: "empresa", etiqueta: "Cuenta", texto: (f) => f.cuenta || "—" },
  { campo: "tipo", etiqueta: "Tipo", texto: (f) => f.tipo || "—" },
  // qué está mal
  { campo: "diagnostico", etiqueta: "Diagnóstico", texto: (f) => `${f.codigo} · ${f.diagnostico}` },
  // la oportunidad de donde nació
  { campo: "oportunidad", etiqueta: "Oportunidad", texto: (f) => f.oportunidad || "—" },
  { campo: "etapaOportunidad", etiqueta: "Etapa de la oportunidad", texto: (f) => f.etapaOportunidad || "—" },
  { campo: "casilla", etiqueta: "¿Lleva implementación o proyecto?", texto: (f) => f.casilla || "—" },
  { campo: "confirmaSinProductos", etiqueta: "Confirma sin productos", texto: (f) => siNo(f.confirmaSinProductos) },
  { campo: "cierreOportunidad", etiqueta: "Cierre de la oportunidad", texto: (f) => textoFecha(f.cierreOportunidad) },
  { campo: "propietarioOportunidad", etiqueta: "Propietario de la oportunidad", texto: (f) => f.propietarioOportunidad || "—" },
  // cómo va el módulo y quién lo creó
  { campo: "responsable", etiqueta: "Responsable", texto: (f) => f.responsable || "Sin responsable" },
  { campo: "etapa", etiqueta: "Etapa del proyecto", texto: (f) => f.etapa || "—" },
  { campo: "creado", etiqueta: "Creada", texto: (f) => textoFecha(f.creado) },
  { campo: "creadaPor", etiqueta: "Creada por", texto: (f) => f.creadaPor || "—" }
];

// nombre, cuenta, oportunidad y diagnóstico pueden ser largos: bajan a la línea siguiente; el resto se queda en una sola línea
function claseColumna(campo) {
  if (campo === "nombre") return "col_nombre";
  if (campo === "diagnostico") return "col_diag";
  if (campo === "empresa" || campo === "oportunidad") return "col_media";
  return "col_corta";
}

function ordenar(lista, { campo, asc }) {
  const dir = asc ? 1 : -1;
  return [...lista].sort((a, b) => {
    let x = a[campo];
    let y = b[campo];
    if (x instanceof Date || y instanceof Date) {
      x = x ? x.getTime() : null;
      y = y ? y.getTime() : null;
    }
    if (x === null || x === undefined || x === "") return 1;
    if (y === null || y === undefined || y === "") return -1;
    if (typeof x === "string") return x.localeCompare(y, "es") * dir;
    return (Number(x) - Number(y)) * dir;
  });
}

function mensajeError(e) {
  return e?.body?.message || e?.message || "No se pudieron cargar los registros mal creados.";
}

export default class ImplementacionesMalCreadasV2 extends NavigationMixin(LightningElement) {
  malCreadas = [];
  cargada = false;
  error;
  periodo = "todos";
  categoria = "todas";
  diagnostico = null;
  orden = { campo: "creado", asc: false };
  limite = PASO_FILAS;
  memo = null;

  connectedCallback() {
    this.cargar();
  }

  // el panel lo llama al actualizar el Dashboard
  @api
  recargar() {
    return this.cargar();
  }

  async cargar() {
    this.error = undefined;
    try {
      const datos = await obtenerMalCreadas();
      this.malCreadas = (datos || []).map((m) => ({
        ...m,
        empresa: m.cuenta || "",
        creado: m.creado ? new Date(m.creado) : null,
        cierreOportunidad: m.cierreOportunidad ? new Date(`${m.cierreOportunidad}T12:00:00`) : null
      }));
      this.cargada = true;
    } catch (e) {
      this.cargada = false;
      this.error = mensajeError(e);
    }
  }

  // la plantilla lee varias propiedades: se calcula una vez por cambio de datos, filtro, orden o paginación
  get vista() {
    const clave = [this.malCreadas, this.periodo, this.categoria, this.diagnostico, this.orden, this.limite, this.cargada, this.error];
    if (this.memo && this.memo.clave.every((v, i) => v === clave[i])) return this.memo.valor;
    const valor = this.calcular();
    this.memo = { clave, valor };
    return valor;
  }

  calcular() {
    const delPeriodo = this.malCreadas.filter((m) => this.periodo === "todos" || (this.periodo === "antes" ? m.antesDeLiberacion : !m.antesDeLiberacion));
    // "ambos": sin producto correcto y además sin responsable (queda dentro de "sin producto correcto")
    const esAmbos = (m) => m.categoria === "sinProducto" && m.sinResponsable === true;
    // "Mal creados" no incluye lo que solo está por asignar responsable: eso está pendiente, no mal hecho (tiene su propia ficha)
    const visibles = delPeriodo.filter((m) =>
      this.categoria === "todas" ? m.categoria === "sinProducto" : this.categoria === "ambos" ? esAmbos(m) : m.categoria === this.categoria
    );
    const cuantas = (cat) => delPeriodo.filter((m) => m.categoria === cat).length;

    const porDiagnostico = new Map();
    for (const m of visibles) {
      const clave = `${m.categoria}-${m.codigo}`;
      if (!porDiagnostico.has(clave)) {
        porDiagnostico.set(clave, {
          clave,
          categoria: m.categoria,
          codigo: m.codigo,
          texto: m.diagnostico,
          etiquetaCategoria: m.categoria === "sinProducto" ? "Sin producto correcto" : "Por asignar responsable",
          cantidad: 0
        });
      }
      porDiagnostico.get(clave).cantidad++;
    }
    const diagnosticos = [...porDiagnostico.values()]
      .sort((a, b) => (a.categoria === b.categoria ? Number(a.codigo) - Number(b.codigo) : a.categoria === "sinProducto" ? -1 : 1))
      .map((d) => ({
        ...d,
        cantidadTexto: fmtNum.format(d.cantidad),
        seleccionado: d.clave === this.diagnostico,
        clase: d.clave === this.diagnostico ? "diag_fila diag_activa" : "diag_fila",
        claseEtiqueta: `etiqueta ${d.categoria}`,
        claseBarra: `barra_relleno ${d.categoria}`
      }));
    const maximo = Math.max(1, ...diagnosticos.map((d) => d.cantidad));
    for (const d of diagnosticos) d.estiloBarra = `width:${Math.max(2, Math.round((d.cantidad / maximo) * 100))}%`;

    // un diagnóstico elegido deja en la tabla solo sus registros; la lista de diagnósticos sigue completa para poder cambiar
    const elegido = diagnosticos.find((x) => x.clave === this.diagnostico);
    const enTabla = elegido ? visibles.filter((m) => `${m.categoria}-${m.codigo}` === elegido.clave) : visibles;
    const ordenadas = ordenar(enTabla, this.orden);
    const mostradas = ordenadas.slice(0, this.limite);

    return {
      cargada: this.cargada,
      hayError: !!this.error,
      error: this.error,
      tarjetas: [
        { valor: "todas", etiqueta: "Mal creados", numero: fmtNum.format(cuantas("sinProducto")), tono: "total" },
        { valor: "sinProducto", etiqueta: "Sin producto correcto", numero: fmtNum.format(cuantas("sinProducto")), tono: "sinProducto" },
        { valor: "sinResponsable", etiqueta: "Por asignar responsable", numero: fmtNum.format(cuantas("sinResponsable")), tono: "sinResponsable" },
        { valor: "ambos", etiqueta: "Sin producto y sin responsable", numero: fmtNum.format(delPeriodo.filter(esAmbos).length), tono: "ambos" }
      ].map((t) => ({
        ...t,
        seleccionada: t.valor === this.categoria,
        clase: `tarjeta ${t.tono}${t.valor === this.categoria ? " tarjeta_activa" : ""}`
      })),
      periodos: PERIODOS.map((p) => ({
        ...p,
        seleccionada: p.valor === this.periodo,
        clase: p.valor === this.periodo ? "segmento segmento_activo" : "segmento"
      })),
      diagnosticos,
      hayDiagnosticos: diagnosticos.length > 0,
      hayFiltroDiagnostico: !!elegido,
      textoFiltroDiagnostico: elegido ? `${elegido.etiquetaCategoria} · ${elegido.codigo} — ${elegido.texto}` : "",
      tabla: this.armarTabla(ordenadas, mostradas)
    };
  }

  armarTabla(ordenadas, mostradas) {
    return {
      total: fmtNum.format(ordenadas.length),
      cuantas: ordenadas.length,
      hayMas: ordenadas.length > mostradas.length,
      textoPaginacion: `Mostrando ${fmtNum.format(mostradas.length)} de ${fmtNum.format(ordenadas.length)}${
        ordenadas.length > mostradas.length ? " · desliza la tabla para ver más" : ""
      }`,
      encabezados: COLUMNAS.map((c) => {
        const activa = this.orden.campo === c.campo;
        return {
          campo: c.campo,
          etiqueta: c.etiqueta,
          clase: c.campo === "nombre" ? "th_nombre" : "",
          aria: activa ? (this.orden.asc ? "ascending" : "descending") : "none",
          icono: activa ? (this.orden.asc ? "utility:arrowup" : "utility:arrowdown") : null,
          textoOrden: activa ? (this.orden.asc ? "Orden ascendente" : "Orden descendente") : ""
        };
      }),
      // el nombre de la implementación y el de la oportunidad abren su registro
      filas: mostradas.map((f) => ({
        id: f.id,
        celdas: COLUMNAS.map((c) => ({
          campo: c.campo,
          texto: c.texto(f),
          clase: claseColumna(c.campo),
          esLigaImplementacion: c.campo === "nombre",
          esLigaOportunidad: c.campo === "oportunidad" && !!f.oportunidadId,
          idImplementacion: f.id,
          idOportunidad: f.oportunidadId
        }))
      }))
    };
  }

  cambiarCategoria(e) {
    this.diagnostico = null;
    this.categoria = e.currentTarget.dataset.valor;
    this.limite = PASO_FILAS;
  }

  cambiarPeriodo(e) {
    this.diagnostico = null;
    this.periodo = e.currentTarget.dataset.valor;
    this.limite = PASO_FILAS;
  }

  cambiarDiagnostico(e) {
    const clave = e.currentTarget.dataset.clave;
    this.diagnostico = this.diagnostico === clave ? null : clave;
    this.limite = PASO_FILAS;
  }

  quitarDiagnostico() {
    this.diagnostico = null;
    this.limite = PASO_FILAS;
  }

  ordenar(e) {
    const campo = e.currentTarget.dataset.campo;
    const asc = this.orden.campo === campo ? !this.orden.asc : COLUMNAS_TEXTO.has(campo);
    this.orden = { campo, asc };
  }

  cargarMasAlDeslizar(e) {
    const el = e.currentTarget;
    if (el.scrollTop + el.clientHeight < el.scrollHeight - 80) return;
    if (this.limite >= this.vista.tabla.cuantas) return;
    this.limite += PASO_FILAS;
  }

  abrirImplementacion(e) {
    this.abrir(e.currentTarget.dataset.id, "Delivery_y_Desarrollo__c");
  }

  abrirOportunidad(e) {
    this.abrir(e.currentTarget.dataset.id, "Opportunity");
  }

  abrir(recordId, objectApiName) {
    if (!recordId) return;
    this[NavigationMixin.Navigate]({ type: "standard__recordPage", attributes: { recordId, objectApiName, actionName: "view" } });
  }
}
