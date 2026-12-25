/// The body of GET /api/v1/sync/folders as marilin-web returns it (L9): all
/// six days in order, each with its customers already in display order.
///
/// Customer 11 (Ana) is on Monday (order 1) and Wednesday (order 2); Monday
/// ends with an unplaced customer; Tuesday, Thursday and Saturday are empty.
Map<String, dynamic> foldersBody() => {
  'data': {
    'days': [
      {
        'day_of_week': 1,
        'last_change': {
          'by': 'Marta',
          'source': 'web',
          'at': '2026-12-20T18:30:00-03:00',
        },
        'customers': [
          {
            'customer_id': 11,
            'order': 1,
            'placed': true,
            'name': 'Ana Pérez',
            'street': 'Belgrano 1200',
            'neighborhood': 'Centro',
            'window_start': '09:00',
            'window_end': '12:00',
          },
          {
            'customer_id': 12,
            'order': 2,
            'placed': true,
            'name': 'Kiosco Sol',
            'street': 'Mitre 45',
            'neighborhood': null,
            'window_start': '14:00',
            'window_end': null,
          },
          {
            'customer_id': 13,
            'order': 3,
            'placed': false,
            'name': 'Bruno Díaz',
            'street': null,
            'neighborhood': null,
            'window_start': null,
            'window_end': null,
          },
        ],
      },
      {'day_of_week': 2, 'last_change': null, 'customers': <Object>[]},
      {
        'day_of_week': 3,
        'last_change': {
          'by': 'Juan',
          'source': 'app',
          'at': '2026-12-21T08:00:00-03:00',
        },
        'customers': [
          {
            'customer_id': 14,
            'order': 1,
            'placed': true,
            'name': 'Carla Ruiz',
            'street': 'Caseros 300',
            'neighborhood': 'Tres Cerritos',
            'window_start': null,
            'window_end': null,
          },
          {
            'customer_id': 11,
            'order': 2,
            'placed': true,
            'name': 'Ana Pérez',
            'street': 'Belgrano 1200',
            'neighborhood': 'Centro',
            'window_start': '09:00',
            'window_end': '12:00',
          },
        ],
      },
      {'day_of_week': 4, 'last_change': null, 'customers': <Object>[]},
      {
        'day_of_week': 5,
        'last_change': null,
        'customers': [
          {
            'customer_id': 15,
            'order': 1,
            'placed': true,
            'name': 'Diego Luna',
            'street': 'Jujuy 10',
            'neighborhood': 'Norte',
            'window_start': '08:00',
            'window_end': '10:00',
          },
        ],
      },
      {'day_of_week': 6, 'last_change': null, 'customers': <Object>[]},
    ],
  },
  'message': null,
};

/// The answer for a driver without customers: 200 with six empty days.
Map<String, dynamic> emptyFoldersBody() => {
  'data': {
    'days': [
      for (var d = 1; d <= 6; d++)
        {'day_of_week': d, 'last_change': null, 'customers': <Object>[]},
    ],
  },
  'message': null,
};
