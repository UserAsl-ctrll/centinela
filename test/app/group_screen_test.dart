import 'package:centinela/app/screens/group_screen.dart';
import 'package:centinela/app/ui/tokens.dart';
import 'package:centinela/core/blackboard.dart';
import 'package:centinela/core/event_bus.dart';
import 'package:centinela/core/events.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late EventBus bus;
  late Blackboard board;
  final now = DateTime.now();

  Future<void> pumpGroup(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: board,
            builder: (_, _) => GroupScreen(board: board, bus: bus),
          ),
        ),
      ),
    );
  }

  setUp(() {
    bus = EventBus();
    board = Blackboard(bus);
    bus
      ..publish(MeshIdentity(source: 't', at: now, nodeId: 'aaaaaaaa', name: 'Ana', personalCode: 'A1B2-C3D4-E5F6'))
      ..publish(
        MeshContacts(
          source: 't',
          at: now,
          contacts: [
            MeshContact(
              nodeId: 'bbbbbbbb',
              name: 'Beto',
              code: 'B0B0-B0B0-B0B0',
              lastSeen: now,
              hops: 2,
              canMessage: true,
              keyChanged: false,
            ),
            MeshContact(
              nodeId: 'cccccccc',
              name: 'Ciro',
              code: 'C1C1-C1C1-C1C1',
              lastSeen: now,
              hops: 1,
              canMessage: true,
              keyChanged: true,
            ),
          ],
        ),
      );
  });

  testWidgets('mensaje privado: elegir persona, escribir y enviar', (tester) async {
    await pumpGroup(tester);
    await tester.pump();
    final sent = <MeshSendDirect>[];
    bus.on<MeshSendDirect>().listen(sent.add);

    await tester.tap(find.byTooltip('Personas del grupo'));
    await tester.pumpAndSettle();
    expect(find.text('A1B2-C3D4-E5F6'), findsOneWidget); // mi código
    expect(find.textContaining('¡Su identidad ha cambiado!'), findsOneWidget); // Ciro
    await tester.tap(find.text('Privado')); // solo Beto: a Ciro no hasta aceptar su identidad
    await tester.pumpAndSettle();

    expect(find.text('Privado para Beto'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Te espero en el coche');
    await tester.tap(find.byTooltip('Enviar'));
    await tester.pump();
    expect(sent.single.toNode, 'bbbbbbbb');
    expect(sent.single.text, 'Te espero en el coche');
  });

  testWidgets('aceptar la identidad nueva de un contacto publica la orden', (tester) async {
    await pumpGroup(tester);
    await tester.pump();
    final trusted = <MeshTrustContact>[];
    bus.on<MeshTrustContact>().listen(trusted.add);
    await tester.tap(find.byTooltip('Personas del grupo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lo he comprobado: aceptar'));
    await tester.pumpAndSettle();
    expect(trusted.single.nodeId, 'cccccccc');
  });

  testWidgets('SOS: confirmar, ver el aviso y cancelar', (tester) async {
    await pumpGroup(tester);
    await tester.pump();
    final sos = <MeshSos>[];
    bus.on<MeshSos>().listen(sos.add);

    await tester.tap(find.byTooltip('SOS'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Qué pasa y dónde (opcional)'), 'Tobillo roto');
    await tester.tap(find.text('Enviar SOS'));
    await tester.pumpAndSettle();
    expect(sos.single.active, isTrue);
    expect(sos.single.note, 'Tobillo roto');

    bus.publish(MeshSosState(source: 't', at: now, active: true, sentCount: 1));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('SOS activo'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pump();
    expect(sos.last.active, isFalse);
  });

  testWidgets('✓✓ y aviso de SOS de otro miembro', (tester) async {
    bus
      ..publish(
        MeshMessage(
          source: 't',
          at: now,
          id: 'm1',
          fromNode: 'aaaaaaaa',
          fromName: 'Ana',
          text: '¿Me oís?',
          hops: 0,
          outgoing: true,
        ),
      )
      ..publish(MeshDelivered(source: 't', at: now, messageId: 'm1', byNode: 'bbbbbbbb', byName: 'Beto'))
      ..publish(
        PeerAlert(
          source: 't',
          at: now,
          fromName: 'Beto',
          fromNode: 'bbbbbbbb',
          level: AlertLevel.critical,
          title: 'SOS',
          body: 'Me he perdido',
          hops: 2,
          sos: true,
        ),
      );
    await pumpGroup(tester);
    await tester.pump();
    expect(find.textContaining('✓✓ lo ha recibido Beto'), findsOneWidget);
    expect(find.textContaining('Beto pide ayuda: Me he perdido'), findsOneWidget);
  });

  testWidgets('pase de lista: contestar y ver el recuento del mío', (tester) async {
    bus
      ..publish(MeshRollCallRequest(source: 't', at: now, requestId: 'r1', fromNode: 'bbbbbbbb', fromName: 'Beto'))
      ..publish(
        MeshRollCallState(
          source: 't',
          at: now,
          requestId: 'mine',
          asked: [
            MeshContact(
              nodeId: 'cccccccc',
              name: 'Ciro',
              code: 'x',
              lastSeen: now,
              hops: 1,
              canMessage: true,
              keyChanged: false,
            ),
            MeshContact(
              nodeId: 'dddddddd',
              name: 'Dani',
              code: 'y',
              lastSeen: now,
              hops: 1,
              canMessage: true,
              keyChanged: false,
            ),
          ],
        ),
      )
      ..publish(MeshRollCallReply(source: 't', at: now, requestId: 'mine', byNode: 'cccccccc', byName: 'Ciro', ok: false));
    await pumpGroup(tester);
    await tester.pump();
    final answers = <MeshRollCallAnswer>[];
    bus.on<MeshRollCallAnswer>().listen(answers.add);

    expect(find.textContaining('Beto pasa lista'), findsOneWidget);
    expect(find.textContaining('Ciro necesita ayuda'), findsOneWidget);
    expect(find.textContaining('1 sin responder (Dani)'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Estoy bien'));
    await tester.pump();
    await tester.pump();
    expect(answers.single.ok, isTrue);
    expect(answers.single.toNode, 'bbbbbbbb');
    expect(find.textContaining('Beto pasa lista'), findsNothing);
  });

  testWidgets('aviso si no respondo: elegir plazo', (tester) async {
    await pumpGroup(tester);
    await tester.pump();
    final sets = <MeshCheckIn>[];
    bus.on<MeshCheckIn>().listen(sets.add);
    await tester.tap(find.text('Aviso si no respondo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cada 2 h'));
    await tester.pumpAndSettle();
    expect(sets.single.interval, const Duration(hours: 2));
  });
}
