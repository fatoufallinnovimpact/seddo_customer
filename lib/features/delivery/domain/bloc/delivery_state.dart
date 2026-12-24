import 'package:equatable/equatable.dart';
import 'package:seddo/core/utils/app_constants.dart';
import 'package:seddo/features/delivery/data/models/delivery_order_model.dart';
import 'package:seddo/features/delivery/data/models/delivery_quote_model.dart';
import 'package:seddo/features/delivery/data/models/nearby_delivery_drivers_model.dart';
import 'package:seddo/features/delivery/domain/models/delivery_stop_point.dart';

class DeliveryState extends Equatable {
  final bool isLoadingQuote;
  final DeliveryQuoteModel? quote;
  final NearbyDeliveryDriversResponseModel? nearbyDrivers;
  final String? quoteError;
  final String? quoteErrorCode;

  /// Liste ordonnée des adresses de livraison (1..3 max : Destination 1, 2, 3)
  final List<DeliveryStopPoint> stops;

  /// 'moto' (EXPRESS / ANY) | 'cargo' (EXPRESS_CAR / CAR)
  final String selectedCategory;

  /// 'ASAP' | 'PLUS_30' | 'IN_2H'
  final String selectedDelay;

  final bool insulatedBag;
  final String pickupNote;

  final bool isSubmittingOrder;
  final bool isLoadingCurrentDelivery;
  final bool isLoadingDeliveryDetails;
  final bool isCancellingDelivery;
  final DeliveryOrderModel? createdOrder;
  final DeliveryCancelResultModel? cancelResult;
  final String? orderError;
  final String? orderErrorCode;
  final String? cancelError;

  const DeliveryState({
    this.isLoadingQuote = false,
    this.quote,
    this.nearbyDrivers,
    this.quoteError,
    this.quoteErrorCode,
    this.stops = const [],
    this.selectedCategory = 'moto',
    this.selectedDelay = 'ASAP',
    this.insulatedBag = false,
    this.pickupNote = '',
    this.isSubmittingOrder = false,
    this.isLoadingCurrentDelivery = false,
    this.isLoadingDeliveryDetails = false,
    this.isCancellingDelivery = false,
    this.createdOrder,
    this.cancelResult,
    this.orderError,
    this.orderErrorCode,
    this.cancelError,
  });

  /// Option active du devis correspondant à la catégorie choisie
  DeliveryOptionModel? get activeOption => quote?.optionFor(selectedCategory);

  int get maxStops => AppConstants.maxDeliveryStops;

  bool get canAddMoreStops => stops.length < maxStops;

  bool get hasMultipleStops => stops.length > 1;

  DeliveryState copyWith({
    bool? isLoadingQuote,
    DeliveryQuoteModel? quote,
    bool clearQuote = false,
    NearbyDeliveryDriversResponseModel? nearbyDrivers,
    String? quoteError,
    String? quoteErrorCode,
    bool clearQuoteError = false,
    List<DeliveryStopPoint>? stops,
    String? selectedCategory,
    String? selectedDelay,
    bool? insulatedBag,
    String? pickupNote,
    bool? isSubmittingOrder,
    bool? isLoadingCurrentDelivery,
    bool? isLoadingDeliveryDetails,
    bool? isCancellingDelivery,
    DeliveryOrderModel? createdOrder,
    bool clearCreatedOrder = false,
    DeliveryCancelResultModel? cancelResult,
    bool clearCancelResult = false,
    String? orderError,
    String? orderErrorCode,
    bool clearOrderError = false,
    String? cancelError,
    bool clearCancelError = false,
  }) {
    return DeliveryState(
      isLoadingQuote: isLoadingQuote ?? this.isLoadingQuote,
      quote: clearQuote ? null : (quote ?? this.quote),
      nearbyDrivers: nearbyDrivers ?? this.nearbyDrivers,
      quoteError: clearQuoteError ? null : (quoteError ?? this.quoteError),
      quoteErrorCode:
          clearQuoteError ? null : (quoteErrorCode ?? this.quoteErrorCode),
      stops: stops ?? this.stops,
      selectedCategory: selectedCategory ?? this.selectedCategory,
      selectedDelay: selectedDelay ?? this.selectedDelay,
      insulatedBag: insulatedBag ?? this.insulatedBag,
      pickupNote: pickupNote ?? this.pickupNote,
      isSubmittingOrder: isSubmittingOrder ?? this.isSubmittingOrder,
      isLoadingCurrentDelivery:
          isLoadingCurrentDelivery ?? this.isLoadingCurrentDelivery,
      isLoadingDeliveryDetails:
          isLoadingDeliveryDetails ?? this.isLoadingDeliveryDetails,
      isCancellingDelivery: isCancellingDelivery ?? this.isCancellingDelivery,
      createdOrder:
          clearCreatedOrder ? null : (createdOrder ?? this.createdOrder),
      cancelResult:
          clearCancelResult ? null : (cancelResult ?? this.cancelResult),
      orderError: clearOrderError ? null : (orderError ?? this.orderError),
      orderErrorCode:
          clearOrderError ? null : (orderErrorCode ?? this.orderErrorCode),
      cancelError: clearCancelError ? null : (cancelError ?? this.cancelError),
    );
  }

  @override
  List<Object?> get props => [
        isLoadingQuote,
        quote,
        nearbyDrivers,
        quoteError,
        quoteErrorCode,
        stops,
        selectedCategory,
        selectedDelay,
        insulatedBag,
        pickupNote,
        isSubmittingOrder,
        isLoadingCurrentDelivery,
        isLoadingDeliveryDetails,
        isCancellingDelivery,
        createdOrder,
        cancelResult,
        orderError,
        orderErrorCode,
        cancelError,
      ];
}
