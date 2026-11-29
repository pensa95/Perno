import SwiftUI
import PernoCore

/// Dock a schermo intero (E1): maniglia, nome dell'esercizio (tenue), riga del set o della fase, tempo enorme al
/// centro, in basso il pulsante principale largo. Nel 3-2-1 il numero compare al posto del tempo dentro
/// l'anello; nei set a tempo l'anello gira intorno al tempo che manca (grafite, con il perno giallo in testa:
/// il giallo da solo non si legge sul fondo chiaro). Trascinando giù dalla maniglia torna il dock piccolo.
struct DockGrande: View {
    struct Conto {
        let valore: Int
        /// Frazione dell'anello rimasta (1 → 0 nei 3 secondi).
        let restante: Double
    }

    let sfondo: Color
    let coloreTenue: Color
    let coloreTesto: Color
    let esercizio: String
    /// «Set 2 · 62,5 kg × 10», o l'etichetta della fase (recupero, cambio, riscaldamento).
    let riga: String
    let tempo: String
    var conto: Conto? = nil
    /// Set a tempo: frazione del tempo che manca (1 → 0).
    var anello: Double? = nil
    var secondario: DockSessione.Secondario? = nil
    var principale: DockSessione.Pulsante? = nil
    /// Tocco sul tempo (recupero: cronometro ↔ conto alla rovescia).
    var azioneTempo: (() -> Void)? = nil
    /// «Annulla» del 3-2-1, al posto del pulsante principale.
    var annulla: (() -> Void)? = nil
    /// Il dock si può abbassare (non durante il 3-2-1).
    var abbassabile = true
    /// Pausa della sessione (F1): tondo in alto a destra; `nil` durante il 3-2-1.
    var pausa: (() -> Void)? = nil
    let abbassa: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            testata
            Spacer(minLength: 12)
            centro
            Spacer(minLength: 12)
            piede
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(sfondo.ignoresSafeArea())
        .overlay(alignment: .topTrailing) {
            if let pausa {
                Button(action: pausa) {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(coloreTesto)
                        .frame(width: 44, height: 44)
                        .background(coloreTenue.opacity(0.18), in: Circle())
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
                .padding(.trailing, 12)
                .accessibilityLabel("Metti in pausa")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    // MARK: Parti

    /// Maniglia, nome e riga: il trascinamento verso il basso parte da qui.
    private var testata: some View {
        VStack(spacing: 6) {
            Capsule()
                .fill(coloreTenue.opacity(0.5))
                .frame(width: 40, height: 5)
                .padding(.top, 8)
                .padding(.bottom, 10)
                .accessibilityHidden(true)
            if !esercizio.isEmpty {
                Text(esercizio)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(coloreTenue)
                    .lineLimit(1)
            }
            Text(riga)
                .font(.title3.weight(.semibold))
                .foregroundStyle(coloreTesto)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 8)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 20).onEnded { gesto in
            guard abbassabile,
                  FullDock.swipe(translationX: gesto.translation.width,
                                 translationY: gesto.translation.height) == .down else { return }
            abbassa()
        })
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: "Riduci il dock") { if abbassabile { abbassa() } }
    }

    @ViewBuilder
    private var centro: some View {
        if let conto {
            Anello(restante: conto.restante, colore: coloreTesto) {
                Text("\(conto.valore)")
                    .font(.piastra(140))
                    .monospacedDigit()
                    .foregroundStyle(coloreTesto)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(conto.valore)")
        } else if let anello {
            Anello(restante: anello, colore: coloreTesto) {
                Text(tempo)
                    .font(.piastra(96))
                    .monospacedDigit()
                    .foregroundStyle(coloreTesto)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(tempo)
        } else if let azioneTempo {
            Button(action: azioneTempo) { tempoEnorme }
                .buttonStyle(.plain)
                .accessibilityHint("Passa tra cronometro e conto alla rovescia")
        } else {
            tempoEnorme
        }
    }

    private var tempoEnorme: some View {
        Text(tempo)
            .font(.piastra(140))
            .monospacedDigit()
            .foregroundStyle(coloreTesto)
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var piede: some View {
        VStack(spacing: 12) {
            if let secondario, annulla == nil {
                Button(action: secondario.azione) {
                    Text(secondario.titolo)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(coloreTesto)
                        .padding(.horizontal, 20)
                        .frame(height: 44)
                        .background(coloreTesto.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            if let annulla {
                Button(action: annulla) {
                    Text("Annulla")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(coloreTesto)
                        .frame(maxWidth: .infinity, minHeight: 72)
                        .background(coloreTesto.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            } else if let principale {
                Button(action: principale.azione) {
                    HStack(spacing: 12) {
                        if let icona = principale.icona {
                            Image(systemName: icona)
                                .font(.system(size: 19, weight: .semibold))
                        }
                        Text(principale.titolo)
                            .font(.system(size: 19, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        if let dettaglio = principale.dettaglio {
                            Text(dettaglio)
                                .font(.system(size: 15, weight: .medium))
                                .monospacedDigit()
                        }
                    }
                    .foregroundStyle(principale.testo)
                    .frame(maxWidth: .infinity, minHeight: 72)
                    .background(principale.sfondo, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Anello che si svuota (3-2-1 e set a tempo): traccia sottile, arco in `colore` e il perno giallo in testa.
private struct Anello<Contenuto: View>: View {
    let restante: Double
    let colore: Color
    @ViewBuilder let contenuto: () -> Contenuto

    var body: some View {
        let frazione = min(1, max(0, restante))
        ZStack {
            Circle().stroke(colore.opacity(0.14), lineWidth: 8)
            Circle()
                .trim(from: 0, to: frazione)
                .stroke(colore, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
            GeometryReader { spazio in
                let raggio = spazio.size.width / 2
                let angolo = Angle.degrees(frazione * 360 - 90).radians
                if frazione > 0.02, frazione < 0.99 {
                    ZStack {
                        Circle().fill(Color.perno).frame(width: 20, height: 20)
                        Circle().fill(Color.suPerno).frame(width: 6, height: 6)
                    }
                    .position(x: raggio + raggio * CGFloat(cos(angolo)),
                              y: raggio + raggio * CGFloat(sin(angolo)))
                }
            }
            contenuto()
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 270)
        .padding(.horizontal, 10)
    }
}
